package client_test

import (
	"context"
	"crypto/tls"
	"errors"
	"io"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
)

// A POST has the same deadline as a GET, and is not retried (C-NET-3).
func TestPostTimesOutWithNoRetry(t *testing.T) {
	t.Parallel()
	s, _ := server(t, func(_ http.ResponseWriter, r *http.Request) {
		_, _ = io.Copy(io.Discard, r.Body) // the server sees the client leave only once the body is read
		select {
		case <-r.Context().Done():
		case <-time.After(2 * time.Second):
		}
	})
	short := 50 * time.Millisecond
	var attempts atomic.Int32
	c := client.Counted(newClient(t, s.URL, func(cfg *apis.Config) { cfg.Timeout = &short }), &attempts)
	_, err := c.Post(context.Background(), "/", "{}")
	if kindOf(err) != apis.KindTimeout || !errors.Is(err, apis.ErrTimeout) || attempts.Load() != 1 {
		t.Errorf("slow reply = %v after %d attempts; want timeout after 1", err, attempts.Load())
	}
}

// TestSecuredGoesStraightWithItsOwnTLS: no proxy, and the other settings stay (receivedInvoice.R1).
func TestSecuredGoesStraightWithItsOwnTLS(t *testing.T) {
	t.Parallel()
	config := &tls.Config{MinVersion: tls.VersionTLS12, ServerName: "invented"}
	c := newClient(t, "http://x")
	own, ok := client.TransportOf(c.Secured("https://y", config)).(*http.Transport)
	if !ok || own.Proxy != nil || !own.DisableKeepAlives || own.TLSClientConfig != config {
		t.Errorf("transport = %#v", own)
	}
	if client.TransportOf(c) == http.RoundTripper(own) {
		t.Error("the first client changed")
	}
}
