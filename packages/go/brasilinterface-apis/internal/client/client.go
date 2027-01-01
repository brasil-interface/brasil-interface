// Package client is the HTTP side of the apis: the options of a call, the GET with its retries, and the reading
// of replies (conventions C-NET-1 to C-NET-3).
package client

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	defaultTimeout = 10 * time.Second
	longestTimeout = 365 * 24 * time.Hour // the HTTP client adds the timeout to a clock; a longer one overflows
	userAgent      = "brasil-interface/1.2.0"
	maxBody        = 32 << 20  // bytes of a 2xx or 404 body, after any gzip the HTTP library undoes (DEC-340)
	maxWait        = 1<<31 - 1 // seconds: the largest Retry-After wait (DEC-343)
)

// transport opens one connection for each request: a request on a kept one can be sent again by net/http itself,
// which breaks the retry count of C-NET-3. It is not http.DefaultTransport, which a program may replace.
var transport = &http.Transport{Proxy: http.ProxyFromEnvironment, DisableKeepAlives: true}

// waits are the pauses before the first and the second retry (C-NET-3).
var waits = [...]time.Duration{time.Second, 2 * time.Second}

// Client is the settings and HTTP client of one call. function is the spec id its errors carry. refusal is set
// by Refusing.
type Client struct {
	function  string
	baseURL   string
	userAgent string
	timeout   time.Duration
	http      *http.Client
	refusal   *refusal
}

// refusal names the argument that a 400 reply refuses (brasilApi.R2).
type refusal struct {
	field, rule string
}

// Refusing is the client of a call whose 400 replies refuse the value named by field and rule: invalid_input.
// Any other status is as before.
func (c *Client) Refusing(field, rule string) *Client {
	d := *c
	d.refusal = &refusal{field: field, rule: rule}
	return &d
}

// Secured is the client of a call to baseURL, which has no final slash, with a TLS of its own. It uses no proxy: the
// connection goes straight to that address (receivedInvoice.R1).
func (c *Client) Secured(baseURL string, config *tls.Config) *Client {
	d, h := *c, *c.http
	h.Transport = &http.Transport{TLSClientConfig: config, DisableKeepAlives: true}
	d.baseURL, d.http = baseURL, &h
	return &d
}

// Reply is the answer of one request. Get gives a 2xx or a 404 only: a 404 is a reply here, because some APIs say
// something in its body. The Body of any other status is not read.
type Reply struct {
	Status   int
	NotFound bool
	Body     []byte
}

// Request is what Send sends: a GET, or a POST of JSON or of XML (SOAP 1.1, with its action) when one is not empty, or
// of Form with the Basic credentials when Form is not nil.
type Request struct {
	Path       string
	JSON       string
	XML        string
	SOAPAction string
	Form       url.Values
	User       string
	Password   string
	MaxBody    int // bytes of the reply
}

// New is the client of one call, with the options applied. A nil ctx and a timeout of 0 or less are
// invalid_argument; a timeout longer than a year is cut to a year.
func New(ctx context.Context, function, defaultBaseURL string, opts []apis.Option) (*Client, error) {
	if ctx == nil {
		return nil, Refuse(function, apis.KindInvalidArgument, "ctx", "C-OPT-2", "ctx is nil")
	}
	return newClient(Settings(opts), function, defaultBaseURL)
}

// Settings is what the options set, before any is checked. A nil option is skipped.
func Settings(opts []apis.Option) apis.Config {
	var cfg apis.Config
	for _, opt := range opts {
		if opt != nil {
			opt(&cfg)
		}
	}
	return cfg
}

// newClient is the client the options describe. Each option is checked here.
func newClient(cfg apis.Config, function, defaultBaseURL string) (*Client, error) {
	timeout := valueOr(cfg.Timeout, defaultTimeout)
	if timeout <= 0 {
		return nil, Refuse(function, apis.KindInvalidArgument, "timeout", "C-NET-2", "timeout must be above 0")
	}
	base := escapeBadPercents(valueOr(cfg.BaseURL, defaultBaseURL))
	if !absoluteHTTP(base) {
		return nil, Refuse(function, apis.KindInvalidArgument, "baseUrl", "C-NET-2",
			"baseUrl must be an absolute http or https URL")
	}
	agent := valueOr(cfg.UserAgent, userAgent)
	if strings.Trim(agent, " ") == "" || !asciiFrom(' ', agent) {
		return nil, Refuse(
			function, apis.KindInvalidArgument, "userAgent", "C-NET-2", "userAgent must be printable ASCII",
		)
	}
	return &Client{
		function:  function,
		baseURL:   strings.TrimSuffix(base, "/"),
		userAgent: agent,
		timeout:   min(timeout, longestTimeout),
		http: &http.Client{
			Transport:     transport,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		},
	}, nil
}

// valueOr is the value v points to, or def for nil.
func valueOr[T any](v *T, def T) T {
	if v == nil {
		return def
	}
	return *v
}

// absoluteHTTP reports whether v is an absolute http or https URL with a host and no query, fragment or
// backslash (C-NET-2). Its authority names one host and a port, and its path has no dot segment (DEC-348, DEC-350).
// url.Parse keeps a bare "?" as ForceQuery and drops a bare "#", so the check is on the text.
func absoluteHTTP(v string) bool {
	_, rest, _ := strings.Cut(v, "://")
	authority, path, _ := strings.Cut(rest, "/")
	if !bracketedHostOK(authority) { // ours goes first: net/url's bracket checks differ between Go releases
		return false
	}
	u, err := url.Parse(v)
	return err == nil && asciiFrom('!', v) && !strings.ContainsAny(v, "?#\\") &&
		(u.Scheme == "http" || u.Scheme == "https") && u.Hostname() != "" &&
		namesOneHost(authority) && !hasDotSegment(path)
}

// bracketedHostOK reports whether the brackets of an authority hold an IPv6 address, with only a port after the `]`
// (DEC-350).
func bracketedHostOK(authority string) bool {
	open, closing := strings.IndexByte(authority, '['), strings.IndexByte(authority, ']')
	if open < 0 && closing < 0 {
		return true
	}
	if open != 0 || closing < 0 {
		return false
	}
	addr, err := netip.ParseAddr(authority[1:closing])
	after := authority[closing+1:]
	return err == nil && addr.Is6() && (after == "" || strings.HasPrefix(after, ":"))
}

// namesOneHost reports whether an authority is one host and an optional port: no user info, no % in the host, and a
// port of 1 to 5 digits with no leading zero, up to 65535. An empty port is refused.
func namesOneHost(authority string) bool {
	if strings.ContainsAny(authority, "@%") {
		return false
	}
	i := strings.LastIndexByte(authority, ':')
	if i < 0 || strings.IndexByte(authority[i:], ']') >= 0 {
		return true // no port, or an IPv6 literal without one
	}
	port := authority[i+1:]
	n, err := strconv.ParseUint(port, 10, 16)
	return err == nil && port[0] != '0' && n > 0
}

// hasDotSegment reports whether a path has a `.` or `..` segment, with its dots percent-encoded or not (DEC-348).
func hasDotSegment(path string) bool {
	dots := strings.NewReplacer("%2e", ".", "%2E", ".")
	for _, seg := range strings.Split(path, "/") {
		if plain := dots.Replace(seg); plain == "." || plain == ".." {
			return true
		}
	}
	return false
}

// escapeBadPercents writes each % that does not start an escape as %25, so the URL parser reads it as text
// (DEC-348). The other characters of C-NET-2 are kept as they are.
func escapeBadPercents(v string) string {
	var b strings.Builder
	for i := 0; i < len(v); i++ {
		if v[i] != '%' || (i+2 < len(v) && isHex(v[i+1]) && isHex(v[i+2])) {
			_ = b.WriteByte(v[i])
			continue
		}
		_, _ = b.WriteString("%25")
	}
	return b.String()
}

func isHex(c byte) bool {
	return strings.IndexByte("0123456789abcdefABCDEF", c) >= 0
}

// asciiFrom reports whether every byte of v is from first to "~". A line break could start another header.
func asciiFrom(first byte, v string) bool {
	for i := range len(v) {
		if v[i] < first || v[i] > '~' {
			return false
		}
	}
	return true
}

// Refuse is the error of a bad argument or option, found before any request.
func Refuse(function string, kind apis.Kind, field, rule, message string) *apis.Error {
	return &apis.Error{Kind: kind, Function: function, Message: message, Rule: rule, Field: field}
}

// Error is an error of this call.
func (c *Client) Error(kind apis.Kind, rule, message string) *apis.Error {
	return &apis.Error{Kind: kind, Function: c.function, Message: message, Rule: rule}
}

// Shape is the upstream error of a reply that does not have the expected shape.
func (c *Client) Shape() *apis.Error {
	return c.Error(apis.KindUpstream, "C-ERR-2", "the reply has an unknown shape")
}

// Get sends GET path, retrying as C-NET-3 says. A cancelled context is not retried.
func (c *Client) Get(ctx context.Context, path string) (Reply, error) {
	for try := 0; ; try++ {
		reply, retry, err := c.attempt(ctx, path)
		if err == nil || !retry || try == len(waits) {
			return reply, err
		}
		if !pause(ctx, waits[try]) {
			return Reply{}, err
		}
	}
}

// attempt is one try of Get. The flag says whether another try can help.
func (c *Client) attempt(ctx context.Context, path string) (Reply, bool, error) {
	reply, retry, err := c.request(ctx, &Request{Path: path, MaxBody: maxBody})
	if err != nil {
		return Reply{}, retry, err
	}
	return reply, retry, c.refused(reply)
}

// Send sends r once, with no retry. A 429 is an error, and any other status is a reply.
func (c *Client) Send(ctx context.Context, r *Request) (Reply, error) {
	reply, _, err := c.request(ctx, r)
	return reply, err
}

// refused is the error of a reply that is not a 2xx or a 404, or nil.
func (c *Client) refused(reply Reply) error {
	switch {
	case readsBody(reply.Status):
		return nil
	case reply.Status == http.StatusBadRequest && c.refusal != nil:
		return &apis.Error{
			Kind: apis.KindInvalidInput, Function: c.function, Message: "refused by the service",
			Rule: c.refusal.rule, Field: c.refusal.field,
		}
	default:
		return c.Error(apis.KindUpstream, "C-ERR-2", fmt.Sprintf("HTTP %d", reply.Status))
	}
}

// readsBody is whether the body of a status is read: a 2xx, and a 404 that can carry the reason.
func readsBody(status int) bool {
	return status == http.StatusNotFound || (status >= 200 && status < 300)
}

// pause waits d, or until ctx ends. It reports whether the wait ran out.
func pause(ctx context.Context, d time.Duration) bool {
	select {
	case <-ctx.Done():
		return false
	case <-time.After(d):
		return true
	}
}

// request is one try. The flag says whether another try can help.
func (c *Client) request(ctx context.Context, r *Request) (Reply, bool, error) {
	tryCtx, cancel := context.WithTimeout(ctx, c.timeout)
	defer cancel()
	req, err := c.newRequest(tryCtx, r)
	if err != nil {
		return Reply{}, false, err
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return Reply{}, true, c.noReply(tryCtx, err)
	}
	defer func() { _ = resp.Body.Close() }()
	return c.reply(tryCtx, resp, r.MaxBody)
}

// reply reads a 2xx or 404 reply, or gives the status alone. A 429 is an error. The flag says whether another try
// can help: only 502, 503 and 504 can (C-NET-3).
func (c *Client) reply(ctx context.Context, resp *http.Response, limit int) (Reply, bool, error) {
	status := resp.StatusCode
	switch {
	case status == http.StatusTooManyRequests:
		e := c.Error(apis.KindRateLimited, "C-ERR-2", "HTTP 429")
		// Two Retry-After headers give no wait (DEC-343).
		if values := resp.Header.Values("Retry-After"); len(values) == 1 {
			e.RetryAfter = retryAfter(values[0])
		}
		return Reply{}, false, e
	case readsBody(status):
		return c.readReply(ctx, resp, limit)
	default:
		return Reply{Status: status}, retryable(status), nil
	}
}

// readReply reads the body of a 2xx or 404 reply. It is at most limit bytes and must be UTF-8 (DEC-340, DEC-341).
func (c *Client) readReply(ctx context.Context, resp *http.Response, limit int) (Reply, bool, error) {
	body, err := io.ReadAll(io.LimitReader(resp.Body, int64(limit)+1))
	switch {
	case err != nil:
		return Reply{}, true, c.noReply(ctx, err)
	case len(body) > limit:
		return Reply{}, false, c.Error(apis.KindUpstream, "C-ERR-2", fmt.Sprintf("the body is over %d MiB", limit>>20))
	case !utf8.Valid(body):
		return Reply{}, false, c.Error(apis.KindUpstream, "C-ERR-2", "the body is not UTF-8")
	}
	return Reply{Status: resp.StatusCode, NotFound: resp.StatusCode == http.StatusNotFound, Body: body}, false, nil
}

// retryable is whether a status can pass on a second try: only 502, 503 and 504 (C-NET-3).
func retryable(status int) bool {
	switch status {
	case http.StatusBadGateway, http.StatusServiceUnavailable, http.StatusGatewayTimeout:
		return true
	}
	return false
}

// noReply is the error of a request that got no reply: timeout when the time ran out, else network. The message is
// fixed. The error of the request holds the URL, and a Focus URL holds the indicator, so no part of it is copied.
func (c *Client) noReply(ctx context.Context, err error) *apis.Error {
	var netErr net.Error
	if errors.Is(ctx.Err(), context.DeadlineExceeded) || (errors.As(err, &netErr) && netErr.Timeout()) {
		return c.Error(apis.KindTimeout, "C-ERR-2", "the request timed out with no reply")
	}
	return c.Error(apis.KindNetwork, "C-ERR-2", "the request got no reply")
}

// Body is the body of a 2xx reply. A 404 is not_found.
func (c *Client) Body(ctx context.Context, path string) ([]byte, error) {
	reply, err := c.Get(ctx, path)
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		return nil, c.Error(apis.KindNotFound, "C-ERR-2", "HTTP 404")
	}
	return reply.Body, nil
}

// Decode reads body as JSON into v. A body of another shape is upstream.
func (c *Client) Decode(body []byte, v any) error {
	if err := strictjson.Unmarshal(body, v); err != nil {
		return c.Shape()
	}
	return nil
}

// List decodes body as a JSON list and converts each record with conv. A null list, or a record conv refuses,
// is upstream.
func List[R, T any](c *Client, body []byte, conv func(R) (T, bool)) ([]T, error) {
	var raw []R
	if err := c.Decode(body, &raw); err != nil {
		return nil, err
	}
	if raw == nil {
		return nil, c.Shape()
	}
	out := make([]T, 0, len(raw))
	for _, r := range raw {
		v, ok := conv(r)
		if !ok {
			return nil, c.Shape()
		}
		out = append(out, v)
	}
	return out, nil
}

// One decodes body as one JSON record and converts it. A null record, or one conv refuses, is upstream.
func One[R, T any](c *Client, body []byte, conv func(R) (T, bool)) (*T, error) {
	var raw *R
	if err := c.Decode(body, &raw); err != nil {
		return nil, err
	}
	if raw == nil {
		return nil, c.Shape()
	}
	v, ok := conv(*raw)
	if !ok {
		return nil, c.Shape()
	}
	return &v, nil
}

// OverCap reports whether v has more than 256 code points. It is counted before Trim (C-NORM-8).
func OverCap(v string) bool {
	return utf8.RuneCountInString(v) > 256
}

// Trim is v without the C-NORM-2 spaces at its ends. Unlike strings.TrimSpace it keeps U+FEFF and U+001C to U+001F.
func Trim(v string) string {
	return strings.TrimFunc(v, isWhiteSpace)
}

func isWhiteSpace(r rune) bool {
	switch {
	case r >= 0x09 && r <= 0x0d, r == 0x20, r == 0x85, r == 0xa0, r == 0x1680,
		r >= 0x2000 && r <= 0x200a, r == 0x2028, r == 0x2029, r == 0x202f, r == 0x205f, r == 0x3000:
		return true
	}
	return false
}

// Plain is v trimmed (C-NORM-2), with every character of seps removed from it (C-NORM-3).
func Plain(v, seps string) string {
	return strings.Map(func(r rune) rune {
		if strings.ContainsRune(seps, r) {
			return -1
		}
		return r
	}, Trim(v))
}

// ufs are the 27 UF codes (C-NORM-9).
var ufs = []string{
	"AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR",
	"PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO",
}

// UfOf is the canonical UF of v: ASCII letters upper-cased, and one of the 27 codes (C-NORM-9). Only ASCII case
// is folded, so a long s does not become S. v is not trimmed here.
func UfOf(v string) (string, bool) {
	up := strings.Map(func(r rune) rune {
		if r >= 'a' && r <= 'z' {
			return r - 'a' + 'A'
		}
		return r
	}, v)
	for _, uf := range ufs {
		if up == uf {
			return uf, true
		}
	}
	return "", false
}
