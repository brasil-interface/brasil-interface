package receivedinvoice_test

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/x509"
	"encoding/gob"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/receivedinvoice"
)

const ruleKey = "receivedInvoice.R2"

// The library writes no file and logs nothing, also when the environment asks for the secrets of the TLS
// (receivedInvoice.R10).
func TestWritesNoFileAndNoLog(t *testing.T) {
	f := start(t, empty())
	refused := start(t, hijacked(func(io.Writer) {}))
	folder := t.TempDir()
	t.Chdir(folder)
	t.Setenv("TMPDIR", folder)
	t.Setenv("HOME", folder)
	t.Setenv("SSLKEYLOGFILE", filepath.Join(folder, "keys"))
	var logged bytes.Buffer
	log.SetOutput(&logged)
	defer log.SetOutput(os.Stderr)
	reader, writer, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	stdout, stderr := os.Stdout, os.Stderr
	os.Stdout, os.Stderr = writer, writer
	good, bad := f.list(), refused.list()
	os.Stdout, os.Stderr = stdout, stderr
	_ = writer.Close()
	printed, _ := io.ReadAll(reader)
	if good != nil || bad == nil {
		t.Errorf("calls = %v, %v", good, bad)
	}
	files, err := os.ReadDir(folder)
	if err != nil || len(files) != 0 || logged.Len() != 0 || len(printed) != 0 {
		t.Errorf("files %v, %v, log %q, output %q", files, err, logged.String(), printed)
	}
}

func TestARequestShowsNothingSecret(t *testing.T) { // receivedInvoice.R10
	t.Parallel()
	company := listRequest(fields{}).Company
	for _, request := range []any{
		company, company.PrivateKeyPem,
		receivedinvoice.ListSinceRequest{Company: company},
		receivedinvoice.GetByNsuRequest{Company: company},
		receivedinvoice.GetByKeyRequest{Company: company},
	} {
		var logged bytes.Buffer
		slog.New(slog.NewTextHandler(&logged, nil)).Info("", "request", request)
		slog.New(slog.NewJSONHandler(&logged, nil)).Info("", "request", request)
		wantHidden(t, logged.String())
		wantHidden(t, string(must(json.Marshal(request))))
		for _, verb := range []string{"%v", "%+v", "%#v", "%s", "%q", "%x", "%d"} {
			wantHidden(t, fmt.Sprintf(verb, request))
			wantHidden(t, fmt.Sprintf("%v "+verb, request, &request))
		}
		// fmt asks no type how to show itself for these two, and gob takes only what it can read back.
		for _, verb := range []string{"%p", "%w"} {
			wantNoSecret(t, fmt.Sprintf(verb, request))
			wantNoSecret(t, fmt.Errorf(verb, request).Error())
		}
		var kept bytes.Buffer
		if err := gob.NewEncoder(&kept).Encode(request); err == nil {
			t.Errorf("gob took %T", request)
		}
		wantNoSecret(t, kept.String())
	}
}

// The zero value of a Secret is an empty text, so an empty request is refused and nothing is sent.
func TestAnEmptyRequestIsRefused(t *testing.T) {
	t.Parallel()
	_, err := receivedinvoice.ListSince(t.Context(), &receivedinvoice.ListSinceRequest{})
	var failure *apis.Error
	if !errors.As(err, &failure) || failure.Kind != apis.KindInvalidArgument || failure.Field != "certificatePem" {
		t.Errorf("error = %v", err)
	}
}

func wantHidden(t *testing.T, text string) {
	t.Helper()
	wantNoSecret(t, text)
	if !strings.Contains(text, "[hidden]") {
		t.Errorf("shown = %s", text)
	}
}

// The three formats of OpenSSL (receivedInvoice.R2).
func TestTakesTheFormatsOfAKey(t *testing.T) {
	t.Parallel()
	company := invented().company
	key, ok := company.key.(*ecdsa.PrivateKey)
	if !ok {
		t.Fatal("the key is not EC")
	}
	private := newRSAKey(2048)
	other := issue(companyName, private, invented().middle, "")
	for name, pair := range map[string][2]string{
		"SEC 1":       {company.pem(), pemOf("EC PRIVATE KEY", must(x509.MarshalECPrivateKey(key)))},
		"PKCS 1":      {other.pem(), pemOf("RSA PRIVATE KEY", x509.MarshalPKCS1PrivateKey(private))},
		"RSA, PKCS 8": {other.pem(), other.keyPem()},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			f := start(t, empty())
			_, err := run(listSince, fields{
				certificateName: pair[0] + invented().middle.pem(), keyName: pair[1],
			}, f.options(nil)...)
			if err != nil || len(f.seen()) != 1 {
				t.Errorf("list = %v", err)
			}
		})
	}
}

// A block that cannot be read, or does not end, is not skipped: the chain would go without it (receivedInvoice.R2).
func TestRefusesABrokenBlock(t *testing.T) {
	t.Parallel()
	a := invented()
	middle, key := a.middle.pem(), a.company.keyPem()
	for _, c := range []struct{ name, field, text string }{
		{"damaged", certificateName, a.company.pem() + strings.Replace(middle, "\n", "\n*", 1)},
		{"with no end", certificateName, a.company.pem() + middle[:len(middle)/2]},
		{"key with no end", keyName, key[:len(key)/2]},
		{"good key, then one with no end", keyName, key + key[:len(key)/2]},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			_, _, err := receivedinvoice.Prepared(context.Background(), listRequest(fields{c.field: c.text}))
			wantFailure(t, err, ruled("invalid_argument", ruleKey, c.field))
		})
	}
}

// Whatever byte of a certificate is damaged, the error is the one of its field (receivedInvoice.R1, R2). A byte that
// only the signature covers is not seen here: the server, or the TLS, checks that.
func TestADamagedCertificateIsABadArgument(t *testing.T) {
	t.Parallel()
	a := invented()
	for i := range a.company.certificate.Raw {
		request := listRequest(fields{certificateName: damaged(a.company, i)})
		_, _, err := receivedinvoice.Prepared(context.Background(), request)
		wantBadArgument(t, err, certificateName, keyName) // another key in it does not match
	}
	for i := range a.serverRoot.certificate.Raw {
		opts := fields{addressName: "https://127.0.0.1:8443/", rootName: damaged(a.serverRoot, i)}.options()
		_, _, err := receivedinvoice.Prepared(context.Background(), listRequest(fields{}), opts...)
		wantBadArgument(t, err, rootName)
	}
}

func wantBadArgument(t *testing.T, err error, names ...string) {
	t.Helper()
	var e *apis.Error
	if err != nil && (!errors.As(err, &e) || e.Kind != apis.KindInvalidArgument || !slices.Contains(names, e.Field)) {
		t.Errorf("error = %#v", err)
	}
}

// The key is read in its turn, before the tax id, and not with its certificate at the end (receivedInvoice.R3).
func TestAKeyThatCannotBeReadComesBeforeTheTaxId(t *testing.T) {
	t.Parallel()
	request := listRequest(fields{keyName: encryptedPem(invented().company.key), "taxId": "bad"})
	_, _, err := receivedinvoice.Prepared(context.Background(), request)
	wantFailure(t, err, ruled("invalid_argument", ruleKey, keyName))
}

// The TLS of Go refuses an RSA key of fewer than 1024 bits. It is told before any request (receivedInvoice.R2).
func TestRefusesAWeakKey(t *testing.T) {
	f := start(t, empty())
	t.Setenv("GODEBUG", "rsa1024min=0") // to make one
	weak := issue(companyName, newRSAKey(512), invented().middle, "")
	t.Setenv("GODEBUG", "rsa1024min=1")
	pair := fields{certificateName: weak.pem(), keyName: weak.keyPem()}
	_, err := run(listSince, pair, f.options(nil)...)
	wantFailure(t, err, ruled("invalid_argument", ruleKey, certificateName))
	pair["stateCode"] = "bad" // the other checks come first
	_, err = run(listSince, pair, f.options(nil)...)
	wantFailure(t, err, ruled("invalid_argument", "receivedInvoice.R3", "stateCode"))
	if len(f.seen()) != 0 {
		t.Error("a request was sent")
	}
}
