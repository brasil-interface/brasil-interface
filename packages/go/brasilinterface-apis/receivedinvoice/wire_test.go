package receivedinvoice_test

import (
	"bytes"
	"context"
	"crypto/tls"
	"encoding/base64"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/receivedinvoice"
)

// What only Go is asked here: the wire and the TLS. What every language must answer alike is in cases_test.go.

const ruleTransport = "C-ERR-2"

// A server of another root or host gets no request (receivedInvoice.R1).
func TestChecksTheCertificateOfTheServer(t *testing.T) {
	t.Parallel()
	for name, own := range map[string]*issued{
		"another root": issue(localhost, newECKey(), issue("Another CA", newECKey(), nil, ""), localhost),
		"another host": issue("127.0.0.2", newECKey(), invented().serverRoot, "127.0.0.2"),
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			f := startWith(t, empty(), &tls.Config{
				Certificates: []tls.Certificate{own.pair()}, ClientAuth: tls.RequireAnyClientCert,
			})
			wantFailure(t, f.list(), ruled("network", ruleTransport, ""))
			if len(f.seen()) != 0 {
				t.Error("a request was sent")
			}
		})
	}
}

// The certificate goes even when the server names other issuers: it may know ours all the same (receivedInvoice.R2).
func TestShowsTheCertificateWhateverIssuersTheServerNames(t *testing.T) {
	t.Parallel()
	f := startWith(t, empty(), &tls.Config{
		Certificates: []tls.Certificate{invented().server.pair()},
		ClientAuth:   tls.RequireAnyClientCert,
		ClientCAs:    invented().serverRoot.pool(),
	})
	if err := f.list(); err != nil || f.seen()[0].client != companyName {
		t.Errorf("list = %v", err)
	}
}

// hijacked answers with what write does to the connection, and then closes it.
func hijacked(write func(io.Writer)) http.HandlerFunc {
	return func(w http.ResponseWriter, _ *http.Request) {
		conn, _, err := http.NewResponseController(w).Hijack()
		if err != nil {
			return
		}
		write(conn)
		_ = conn.Close()
	}
}

// Nothing is retried (receivedInvoice.R4), and no part of the reply is in the error (receivedInvoice.R10).
func TestABrokenReplyIsOneRequest(t *testing.T) {
	t.Parallel()
	body := shared().Texts["empty"]
	for name, c := range map[string]struct {
		kind, reply string
	}{
		"closed":    {"network", ""},
		"cut short": {"network", "HTTP/1.1 200 OK\r\nContent-Length: 99999\r\n\r\n" + body},
		"not UTF-8": {"upstream", "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n" + body + "\xff"},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			f := start(t, hijacked(func(w io.Writer) { _, _ = io.WriteString(w, c.reply) }))
			wantFailure(t, f.list(), ruled(c.kind, ruleTransport, ""))
			if len(f.seen()) != 1 {
				t.Errorf("%d requests", len(f.seen()))
			}
		})
	}
}

// A reply with no end is read up to 16 MiB, not to its end or the time limit (receivedInvoice.R4).
func TestStopsReadingAtTheLimit(t *testing.T) {
	t.Parallel()
	var sent atomic.Int64
	f := start(t, func(w http.ResponseWriter, _ *http.Request) {
		block := []byte(strings.Repeat(" ", 1<<20))
		for range 64 {
			n, err := w.Write(block)
			sent.Add(int64(n))
			if err != nil {
				return
			}
		}
	})
	wantFailure(t, f.list(), ruled("upstream", ruleTransport, ""))
	f.server.Close()          // it waits for the handler
	if sent.Load() > 32<<20 { // what the sockets hold comes on top of the 16
		t.Errorf("the client took %d bytes", sent.Load())
	}
}

// A server that says nothing, or a byte now and then, is a timeout, with one request (receivedInvoice.R4).
func TestTheTimeLimitIsForTheWholeReply(t *testing.T) {
	t.Parallel()
	for name, first := range map[string]string{
		"nothing": "", "slowly": "HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\n",
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			f := start(t, hijacked(slowly(first)))
			began := time.Now()
			err := f.list(apis.WithTimeout(2 * time.Second))
			wantFailure(t, err, ruled("timeout", ruleTransport, ""))
			if took := time.Since(began); took > 5*time.Second || len(f.seen()) != 1 {
				t.Errorf("%v, %d requests", took, len(f.seen()))
			}
		})
	}
}

// slowly writes first and then a space each 50 ms, for 6 s. With no first it writes nothing.
func slowly(first string) func(io.Writer) {
	return func(w io.Writer) {
		next := strings.Repeat(" ", min(1, len(first)))
		_, _ = io.WriteString(w, first)
		for range 120 {
			time.Sleep(50 * time.Millisecond)
			_, _ = io.WriteString(w, next)
		}
	}
}

// An address that only has a good one in it is refused (receivedInvoice.R1). Nothing is sent.
func TestRefusesAnAddressAroundAGoodOne(t *testing.T) {
	t.Parallel()
	change := fields{addressName: "https://evil.example/https://127.0.0.1:8443/"}
	opts := merged(shared().Base["options"], change).options()
	_, _, err := receivedinvoice.Prepared(context.Background(), listRequest(fields{}), opts...)
	wantFailure(t, err, ruled("invalid_argument", "receivedInvoice.R1", addressName))
}

// A small gzip of 1 GiB is read up to 1 MiB (receivedInvoice.R4). It runs alone in another process, because
// the memory counted is the one of the whole process.
func TestStopsAtAGzipBomb(t *testing.T) {
	t.Parallel()
	const alone = "INVENTED_ALONE"
	if runtime.GOOS != "linux" {
		t.Skip("no /proc/self/exe")
	}
	if os.Getenv(alone) == "" {
		again := exec.CommandContext(t.Context(), "/proc/self/exe", "-test.run=^TestStopsAtAGzipBomb$")
		again.Env = append(os.Environ(), alone+"=1")
		if out, err := again.CombinedOutput(); err != nil {
			t.Errorf("%v: %s", err, out)
		}
		return
	}
	member := must(base64.StdEncoding.DecodeString(gzipped(strings.Repeat(" ", 1<<20))))
	bomb := base64.StdEncoding.EncodeToString(bytes.Repeat(member, 1024))
	f := start(t, saying(&replyRecipe{recipe: recipe{Text: "page"}, Documents: []document{{Content: &bomb}}}))
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	got, err := run(listSince, fields{}, f.options(nil)...)
	runtime.ReadMemStats(&after)
	page, ok := got.(*receivedinvoice.Page)
	if err != nil || !ok || page.Documents[0].Type != receivedinvoice.TypeUnreadable || page.Documents[0].XML != nil {
		t.Errorf("list = %+v, %v", page, err)
	}
	if used := after.TotalAlloc - before.TotalAlloc; used > 128<<20 {
		t.Errorf("it took %d bytes", used)
	}
}

// A root of another namespace is another document (receivedInvoice.R5).
func TestADocumentIsOfTheNamespaceOfTheInvoices(t *testing.T) {
	t.Parallel()
	for _, name := range []string{"nfeProc", "resNFe", "procEventoNFe", "resEvento"} {
		content := gzipped("<" + name + ` xmlns="another"/>`)
		f := start(t, saying(&replyRecipe{recipe: recipe{Text: "page"}, Documents: []document{{Content: &content}}}))
		got, err := run(listSince, fields{}, f.options(nil)...)
		page, ok := got.(*receivedinvoice.Page)
		if err != nil || !ok || page.Documents[0].Type != receivedinvoice.TypeOther {
			t.Errorf("%s = %+v, %v", name, page, err)
		}
	}
}

func TestSendsTheUserAgent(t *testing.T) {
	t.Parallel()
	f := start(t, empty())
	if err := f.list(apis.WithUserAgent("invented"), nil); err != nil {
		t.Fatal(err)
	}
	header := f.seen()[0].header
	if header.Get("User-Agent") != "invented" || header.Get("Accept") != "text/xml" {
		t.Errorf("header = %v", header)
	}
}

func TestANilContextIsRefused(t *testing.T) {
	t.Parallel()
	var none context.Context
	_, err := receivedinvoice.ListSince(none, nil)
	wantFailure(t, err, ruled("invalid_argument", "C-OPT-2", "ctx"))
}

func TestWordsTheWaitWithThePosition(t *testing.T) {
	t.Parallel()
	f := start(t, saying(&replyRecipe{recipe: recipe{
		Text: "empty", Replace: [][2]string{{"<cStat>137<", "<cStat>656<"}},
	}}))
	want := "cStat 656: too many queries, wait one hour; the last NSU is 000000000000007"
	if err := f.list(); fmt.Sprint(err) != want {
		t.Errorf("error = %v; want %s", err, want)
	}
}
