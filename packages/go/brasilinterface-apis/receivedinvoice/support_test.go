package receivedinvoice_test

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/tls"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"maps"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/receivedinvoice"
)

// The cases that every language must answer alike. How to read them is in `about`, at the top of the file.

const (
	casesFile = "../../../../spec/domains/receivedInvoice/cases.json"
	listSince = "listSince"
	getByNsu  = "getByNsu"
	getByKey  = "getByKey"

	certificateName = "certificatePem"
	keyName         = "privateKeyPem"
	addressName     = "baseUrl"
	rootName        = "serverCaPem"
)

type fields map[string]any

type failure struct {
	Kind       string
	Rule       *string
	Field      string
	RetryAfter float64
	Says       []string
	SaysNot    []string
}

type expected struct {
	Error   *failure
	Returns any
	Sends   string
	URL     string
}

// recipe is a text: a name of texts or the text itself, then the changes.
type recipe struct {
	Text    string
	Replace [][2]string
	Fill    []any
	PadTo   int
}

type document struct {
	recipe
	Nsu     json.RawMessage
	Schema  json.RawMessage
	Content *string
}

type replyRecipe struct {
	recipe
	Documents []document
	Status    int
	Headers   map[string]string
}

type argumentCase struct {
	ID      string
	Fn      string
	Needs   []string
	Request fields
	Options fields
	Expect  expected
}

type replyCase struct {
	ID      string
	Request fields
	Reply   replyRecipe
	Expect  map[string]expected
}

type wire struct {
	Method, Path, Body string
	Headers            map[string]string
}

type sharedCases struct {
	Secrets   []string
	Request   wire
	Base      map[string]fields
	PemTexts  map[string]string
	Texts     map[string]string
	Arguments []argumentCase
	Addresses []argumentCase
	Replies   []replyCase
}

var shared = sync.OnceValue(func() *sharedCases {
	cases := &sharedCases{}
	if err := json.Unmarshal(must(os.ReadFile(casesFile)), cases); err != nil {
		panic(err)
	}
	return cases
})

// runs reports whether Go can do what a case needs. The compiler refuses another type and a name out of a signature,
// and crypto/tls takes a key of 1024 bits: TestRefusesAWeakKey has a weaker one.
func runs(c *argumentCase) bool {
	return !slices.ContainsFunc(c.Needs, func(need string) bool {
		return need == "wrongType" || need == "unknownName" || need == "refusesWeakKey"
	})
}

// merged is the maps one after the other; a later value wins.
func merged(all ...fields) fields {
	out := fields{}
	for _, each := range all {
		maps.Copy(out, each)
	}
	return out
}

// text is a field as text, with the PEM in the place of its names. A null or absent one is nil.
func (f fields) text(name string) *string {
	switch v := f[name].(type) {
	case nil:
		return nil
	case string:
		return &v
	case map[string]any:
		names, ok := v["pem"].([]any)
		if !ok {
			panic(name + " has no pem")
		}
		var all strings.Builder
		for _, each := range names {
			_, _ = all.WriteString(invented().pems[fmt.Sprint(each)])
		}
		text := all.String()
		return &text
	default:
		panic(fmt.Sprintf("%s is %T", name, v))
	}
}

func (f fields) plain(name string) string {
	if v := f.text(name); v != nil {
		return *v
	}
	return ""
}

func (f fields) company() receivedinvoice.Company {
	return receivedinvoice.Company{
		CertificatePem: receivedinvoice.NewSecret(f.plain(certificateName)),
		PrivateKeyPem:  receivedinvoice.NewSecret(f.plain(keyName)),
		TaxId:          receivedinvoice.NewSecret(f.plain("taxId")),
		Environment:    receivedinvoice.Environment(f.plain("environment")),
		StateCode:      f.text("stateCode"),
	}
}

func (f fields) options() []receivedinvoice.Option {
	var out []receivedinvoice.Option
	if v := f.text(addressName); v != nil {
		out = append(out, apis.WithBaseUrl(*v))
	}
	if v := f.text(rootName); v != nil {
		out = append(out, receivedinvoice.WithServerCaPem(*v))
	}
	if v, ok := f["timeout"].(float64); ok {
		out = append(out, apis.WithTimeout(time.Duration(v*float64(time.Second))))
	}
	return out
}

// listRequest is the request of ListSince with a change, or nil for a null one.
func listRequest(change fields) *receivedinvoice.ListSinceRequest {
	if change == nil {
		return nil
	}
	f := merged(shared().Base["request"], shared().Base[listSince], change)
	return &receivedinvoice.ListSinceRequest{Company: f.company(), AfterNsu: f.text("afterNsu")}
}

// run calls the function fn. A nil change is a null request.
func run(fn string, change fields, opts ...receivedinvoice.Option) (any, error) {
	ctx := context.Background()
	f := merged(shared().Base["request"], shared().Base[fn], change)
	switch fn {
	case listSince:
		return errorOr(receivedinvoice.ListSince(ctx, listRequest(change), opts...))
	case getByNsu:
		var request *receivedinvoice.GetByNsuRequest
		if change != nil {
			request = &receivedinvoice.GetByNsuRequest{Company: f.company(), Nsu: f.plain("nsu")}
		}
		return errorOr(receivedinvoice.GetByNsu(ctx, request, opts...))
	default:
		var request *receivedinvoice.GetByKeyRequest
		if change != nil {
			request = &receivedinvoice.GetByKeyRequest{Company: f.company(), Key: f.plain("key")}
		}
		return errorOr(receivedinvoice.GetByKey(ctx, request, opts...))
	}
}

func errorOr[T any](v *T, err error) (any, error) {
	return v, errors.Join(err)
}

func (r recipe) make() string {
	text, ok := shared().Texts[r.Text]
	if !ok {
		text = r.Text
	}
	for _, change := range r.Replace {
		if !strings.Contains(text, change[0]) {
			panic("the text has no " + change[0])
		}
		text = strings.Replace(text, change[0], change[1], 1)
	}
	if len(r.Fill) == 3 { // the mark, the text and how many times
		times, ok := r.Fill[2].(float64)
		if !ok {
			panic("fill has no number")
		}
		text = strings.Replace(text, fmt.Sprint(r.Fill[0]), strings.Repeat(fmt.Sprint(r.Fill[1]), int(times)), 1)
	}
	return text + strings.Repeat(" ", max(0, r.PadTo-len(text)))
}

func gzipped(text string) string {
	var out bytes.Buffer
	w := gzip.NewWriter(&out)
	_, _ = io.WriteString(w, text)
	_ = w.Close()
	return base64.StdEncoding.EncodeToString(out.Bytes())
}

// attribute is an attribute of a docZip: def when the case has none, and nothing for null.
func attribute(name string, given json.RawMessage, def string) string {
	value := &def
	if given != nil {
		if err := json.Unmarshal(given, &value); err != nil {
			panic(err)
		}
	}
	if value == nil {
		return ""
	}
	return " " + name + `="` + *value + `"`
}

func (r *replyRecipe) body() string {
	var all strings.Builder
	for i := range r.Documents {
		d := &r.Documents[i]
		content := d.Content
		if content == nil {
			zipped := gzipped(d.make())
			content = &zipped
		}
		_, _ = fmt.Fprintf(&all, "<docZip%s%s>%s</docZip>",
			attribute("NSU", d.Nsu, "000000000000007"), attribute("schema", d.Schema, "x_v1.01.xsd"), *content)
	}
	return strings.ReplaceAll(r.make(), "{documents}", all.String())
}

// returns is what a call must give, with the text of each document in the place of `sent`.
func (r *replyRecipe) returns(want any) any {
	whole, ok := want.(map[string]any)
	if !ok {
		return want
	}
	documents, isPage := whole["documents"].([]any)
	if !isPage {
		documents = []any{whole}
	}
	for i, each := range documents {
		if d, ok := each.(map[string]any); ok && d["xml"] == "sent" {
			d["xml"] = r.Documents[i].make()
		}
	}
	return whole
}

type seen struct {
	method, path, body, client string
	header                     http.Header
}

// fake is an invented tax authority on this computer. It takes only certificates of the invented company root.
type fake struct {
	server *httptest.Server
	answer http.HandlerFunc
	mu     sync.Mutex
	all    []seen
}

func (f *fake) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	body, _ := io.ReadAll(r.Body)
	name := r.TLS.PeerCertificates[0].Subject.CommonName
	f.mu.Lock()
	f.all = append(f.all, seen{r.Method, r.URL.Path, string(body), name, r.Header})
	f.mu.Unlock()
	f.answer(w, r)
}

func (f *fake) seen() []seen {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.all
}

func (f *fake) options(change fields) []receivedinvoice.Option {
	return merged(fields{addressName: f.server.URL + "/"}, shared().Base["options"], change).options()
}

// list calls ListSince with the good request.
func (f *fake) list(opts ...receivedinvoice.Option) error {
	_, err := run(listSince, fields{}, append(f.options(nil), opts...)...)
	return err
}

func start(t *testing.T, answer http.HandlerFunc) *fake {
	t.Helper()
	return startWith(t, answer, &tls.Config{
		Certificates: []tls.Certificate{invented().server.pair()},
		ClientAuth:   tls.RequireAndVerifyClientCert,
		ClientCAs:    invented().root.pool(),
	})
}

func startWith(t *testing.T, answer http.HandlerFunc, config *tls.Config) *fake {
	t.Helper()
	f := &fake{answer: answer}
	f.server = httptest.NewUnstartedServer(f)
	f.server.TLS = config
	f.server.Config.ErrorLog = log.New(io.Discard, "", 0)
	f.server.StartTLS()
	t.Cleanup(f.server.Close)
	return f
}

// saying answers with a reply of the cases.
func saying(r *replyRecipe) http.HandlerFunc {
	body := r.body()
	return func(w http.ResponseWriter, _ *http.Request) {
		for name, value := range r.Headers {
			w.Header().Set(name, value)
		}
		w.WriteHeader(max(r.Status, 200))
		_, _ = io.WriteString(w, body)
	}
}

func empty() http.HandlerFunc {
	return saying(&replyRecipe{recipe: recipe{Text: "empty"}})
}

func ruled(kind, rule, field string) *failure {
	return &failure{Kind: kind, Rule: &rule, Field: field}
}

// wantFailure compares an error with the one of a case, and looks for secrets in it (receivedInvoice.R10).
func wantFailure(t *testing.T, err error, want *failure) {
	t.Helper()
	var e *apis.Error
	if !errors.As(err, &e) {
		t.Fatalf("error = %v; want %+v", err, *want)
	}
	wait := new(time.Duration)
	if e.RetryAfter != nil {
		wait = e.RetryAfter
	}
	rule := e.Rule
	if want.Rule != nil {
		rule = *want.Rule
	}
	got := failure{Kind: string(e.Kind), Rule: &e.Rule, Field: e.Field, RetryAfter: wait.Seconds()}
	if (got.Kind != want.Kind) || got.Field != want.Field || e.Rule != rule || got.RetryAfter != want.RetryAfter {
		t.Errorf("error = %+v; want %+v", *e, *want)
	}
	wantMessage(t, e.Message, want)
	if errors.Unwrap(e) != nil {
		t.Error("the error has a cause")
	}
	wantNoSecret(t, fmt.Sprintf("%v %+v %#v", err, *e, *e))
}

func wantMessage(t *testing.T, message string, want *failure) {
	t.Helper()
	missing := func(text string) bool { return !strings.Contains(message, text) }
	shown := func(text string) bool { return strings.Contains(message, text) }
	if slices.ContainsFunc(want.Says, missing) || slices.ContainsFunc(want.SaysNot, shown) {
		t.Errorf("message = %q; want %q and no %q", message, want.Says, want.SaysNot)
	}
}
