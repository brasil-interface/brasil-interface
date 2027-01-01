package govbr_test

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"math/big"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/govbr"
)

// Every person, client, code and key here is invented, and the keys are new in each run.
const (
	verifier  = "invented-verifier-0123456789-0123456789-abcdef"
	clientId  = "test-client.example"
	secret    = "invented-secret"
	code      = "invented-code"
	stateText = "state-1"
	nonceText = "nonce-1"
	redirect  = "https://app.example/back"
	person    = "00000000191"
	keyName   = "rsa1"
	another   = "another"

	upstream     = "upstream"
	badInput     = "invalid_input"
	badCall      = "invalid_argument"
	transport    = "C-ERR-2"
	ruleReply    = "govbr.R5"
	ruleClaims   = "govbr.R6"
	ruleVerifier = "govbr.R3"
	ruleIssuer   = "govbr.R1"
	issuerName   = "issuer"
	stateName    = "state"
	codeName     = "code"

	nonceName    = "nonce"
	ruleLogin    = "govbr.R2"
	verifierName = "codeVerifier"
	ruleCall     = "govbr.R4"
	kidName      = "kid"
	algName      = "alg"
	rs512        = "RS512"
	audName      = "aud"
	expName      = "exp"
	nbfName      = "nbf"
	azpName      = "azp"
	verifiedName = "email_verified"
	amrName      = "amr"
	levelName    = "reliability_info"
	issName      = "iss"
	subName      = "sub"
	ktyName      = "kty"
)

// object is a JSON object. A nil value is a JSON null; removed takes the member out.
type object map[string]any

type removed struct{}

var signingKeys = sync.OnceValue(func() [2]*rsa.PrivateKey {
	return [2]*rsa.PrivateKey{newKey(2048), newKey(2048)}
})

func newKey(bits int) *rsa.PrivateKey {
	key, err := rsa.GenerateKey(rand.Reader, bits)
	if err != nil {
		panic(err)
	}
	return key
}

func good() *rsa.PrivateKey {
	return signingKeys()[0]
}

func other() *rsa.PrivateKey {
	return signingKeys()[1]
}

func b64(v []byte) string {
	return base64.RawURLEncoding.EncodeToString(v)
}

func toJSON(v any) []byte {
	out, err := json.Marshal(v)
	if err != nil {
		panic(err)
	}
	return out
}

// with is base with the members of change set, or taken out.
func with(base, change object) object {
	out := maps.Clone(base)
	maps.Copy(out, change)
	maps.DeleteFunc(out, func(_ string, v any) bool { return v == removed{} })
	return out
}

func jwkOf(key *rsa.PrivateKey, change object) object {
	e := big.NewInt(int64(key.E)).Bytes()
	return with(object{ktyName: "RSA", kidName: keyName, "n": b64(key.N.Bytes()), "e": b64(e)}, change)
}

// input is the part of a token that is signed.
func input(header, claims object) string {
	return b64(toJSON(with(object{algName: "RS256", kidName: keyName}, header))) + "." + b64(toJSON(claims))
}

func signedBy(key *rsa.PrivateKey, header, claims object) string {
	hash := crypto.SHA256
	if header[algName] == "RS512" {
		hash = crypto.SHA512
	}
	text := input(header, claims)
	h := hash.New()
	_, _ = io.WriteString(h, text)
	signature, err := rsa.SignPKCS1v15(rand.Reader, key, hash, h.Sum(nil))
	if err != nil {
		panic(err)
	}
	return text + "." + b64(signature)
}

type canned struct {
	status   int
	body     string
	location string
	wait     time.Duration
}

type seen struct {
	line, authorization, contentType, body string
}

// fake is a gov.br on this computer. The test sets its replies before the call.
type fake struct {
	issuer     string
	token, jwk canned
	mu         sync.Mutex
	requests   []seen
}

func (f *fake) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	body, _ := io.ReadAll(r.Body)
	f.mu.Lock()
	f.requests = append(f.requests, seen{
		r.Method + " " + r.URL.Path, r.Header.Get("Authorization"), r.Header.Get("Content-Type"), string(body),
	})
	f.mu.Unlock()
	reply := f.token
	if r.URL.Path == "/jwk" {
		reply = f.jwk
	}
	select {
	case <-time.After(reply.wait):
	case <-r.Context().Done():
	}
	if reply.location != "" {
		w.Header().Set("Location", reply.location)
	}
	w.WriteHeader(reply.status)
	_, _ = io.WriteString(w, reply.body)
}

func (f *fake) sent() []seen {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.requests
}

func start(t *testing.T) *fake {
	t.Helper()
	f := &fake{}
	s := httptest.NewServer(f)
	t.Cleanup(s.Close)
	f.issuer = s.URL + "/"
	f.serveKeys(jwkOf(good(), object{"use": "sig", algName: "RS256"}))
	f.serve(signedBy(good(), nil, f.claims(nil)))
	return f
}

func (f *fake) claims(change object) object {
	return with(object{
		issName: f.issuer, audName: clientId, subName: person, nonceName: nonceText, expName: time.Now().Unix() + 60,
	}, change)
}

func (f *fake) serve(token any) {
	f.token = canned{status: http.StatusOK, body: string(toJSON(object{"access_token": "invented", "id_token": token}))}
}

func (f *fake) serveKeys(keys ...object) {
	f.jwk = canned{status: http.StatusOK, body: string(toJSON(object{"keys": keys}))}
}

func (f *fake) request() *govbr.ExchangeRequest {
	return &govbr.ExchangeRequest{
		ClientId: clientId, ClientSecret: secret, RedirectURI: redirect, Code: code, State: stateText,
		ExpectedState: stateText, ExpectedNonce: nonceText, CodeVerifier: verifier, Issuer: f.issuer,
	}
}

func (f *fake) exchange() (*govbr.Session, error) {
	session, err := govbr.ExchangeCode(context.Background(), f.request())
	return session, errors.Join(err)
}

// wantFailure checks the kind, rule and field of err, and that nothing secret is in it (govbr.R8).
func wantFailure(t *testing.T, err error, kind, rule, field string) {
	t.Helper()
	var e *apis.Error
	if !errors.As(err, &e) || string(e.Kind) != kind || e.Rule != rule || e.Field != field {
		t.Fatalf("error = %#v; want %s %s %q", e, kind, rule, field)
	}
	wantNoSecret(t, fmt.Sprintf("%v %+v %#v", err, *e, *e))
	if errors.Unwrap(e) != nil {
		t.Error("the error has a cause")
	}
}

func wantNoSecret(t *testing.T, shown string) {
	t.Helper()
	for _, hidden := range []string{secret, code, verifier, stateText, nonceText, person, "eyJ"} {
		if strings.Contains(shown, hidden) {
			t.Errorf("%s shows %s", shown, hidden)
		}
	}
}

func queryOf(t *testing.T, text string) url.Values {
	t.Helper()
	query, err := url.ParseQuery(text)
	if err != nil {
		t.Fatal(err)
	}
	return query
}
