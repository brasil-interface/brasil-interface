package receivedinvoice_test

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"reflect"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/receivedinvoice"
)

// Bad arguments stop before any request, and good ones send this one (receivedInvoice.R2 to R4).
func TestSharedArguments(t *testing.T) {
	t.Parallel()
	for _, c := range shared().Arguments {
		if runs(&c) {
			t.Run(c.ID, func(t *testing.T) {
				t.Parallel()
				checkArguments(t, &c)
			})
		}
	}
}

func checkArguments(t *testing.T, c *argumentCase) {
	t.Helper()
	f := start(t, empty())
	_, err := run(c.Fn, c.Request, f.options(c.Options)...)
	if c.Expect.Error == nil {
		wantSent(t, f, err, c.Expect.Sends)
		return
	}
	wantFailure(t, err, c.Expect.Error)
	if len(f.seen()) != 0 {
		t.Error("a request was sent")
	}
}

func wantSent(t *testing.T, f *fake, err error, content string) {
	t.Helper()
	all, want := f.seen(), shared().Request
	if err != nil || len(all) != 1 {
		t.Fatalf("%d requests, %v", len(all), err)
	}
	got := all[0]
	body := strings.Replace(want.Body, "{content}", content, 1)
	if got.method != want.Method || got.path != want.Path || got.body != body || got.client != companyName {
		t.Errorf("sent %s %s from %s\n%s\nwant\n%s", got.method, got.path, got.client, got.body, body)
	}
	for name, value := range want.Headers {
		if got.header.Get(name) != value {
			t.Errorf("%s = %q; want %q", name, got.header.Get(name), value)
		}
	}
}

// The address is one of a closed list (receivedInvoice.R1). Nothing is sent: Prepared stops before that.
func TestSharedAddresses(t *testing.T) {
	t.Parallel()
	for _, c := range shared().Addresses {
		t.Run(c.ID, func(t *testing.T) {
			t.Parallel()
			checkAddress(t, &c)
		})
	}
}

func checkAddress(t *testing.T, c *argumentCase) {
	t.Helper()
	got, config, err := receivedinvoice.Prepared(context.Background(), listRequest(c.Request), c.Options.options()...)
	if c.Expect.Error != nil {
		wantFailure(t, err, c.Expect.Error)
		return
	}
	if err != nil || got != c.Expect.URL {
		t.Fatalf("address = %s, %v; want %s", got, err, c.Expect.URL)
	}
	var roots *x509.CertPool // those of the platform
	if c.Options[addressName] != nil {
		roots = invented().serverRoot.pool()
	}
	if (roots == nil) != (config.RootCAs == nil) || !roots.Equal(config.RootCAs) {
		t.Errorf("roots = %v", config.RootCAs)
	}
	wantSafe(t, config)
}

func wantSafe(t *testing.T, config *tls.Config) {
	t.Helper()
	if config.InsecureSkipVerify || config.MinVersion != tls.VersionTLS12 || config.KeyLogWriter != nil ||
		config.Renegotiation != tls.RenegotiateOnceAsClient {
		t.Errorf("config = %+v", config)
	}
}

// Each reply gives this result or error, with one request (receivedInvoice.R4 to R10).
func TestSharedReplies(t *testing.T) {
	t.Parallel()
	for _, c := range shared().Replies {
		for fn, want := range c.Expect {
			t.Run(c.ID+"/"+fn, func(t *testing.T) {
				t.Parallel()
				checkReply(t, &c, fn, &want)
			})
		}
	}
}

func checkReply(t *testing.T, c *replyCase, fn string, want *expected) {
	t.Helper()
	f := start(t, saying(&c.Reply))
	got, err := run(fn, merged(c.Request), f.options(nil)...)
	if len(f.seen()) != 1 {
		t.Errorf("%d requests", len(f.seen()))
	}
	if want.Error != nil {
		wantFailure(t, err, want.Error)
		return
	}
	if err != nil {
		t.Fatal(err)
	}
	var plain any
	if err := json.Unmarshal(must(json.Marshal(got)), &plain); err != nil {
		t.Fatal(err)
	}
	if whole := c.Reply.returns(want.Returns); !reflect.DeepEqual(plain, whole) {
		t.Errorf("got  %.2000v\nwant %.2000v", plain, whole)
	}
}
