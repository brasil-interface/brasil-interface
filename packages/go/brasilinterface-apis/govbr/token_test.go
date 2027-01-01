package govbr_test

import (
	"crypto/hmac"
	"crypto/sha256"
	"crypto/x509"
	"encoding/hex"
	"encoding/pem"
	"io"
	"net/http"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/govbr"
)

func ptr[T any](v T) *T {
	return &v
}

func TestExchangeCodeReturnsWhoLoggedIn(t *testing.T) {
	t.Parallel()
	f := start(t)
	exp := time.Now().Unix() + 60
	f.serve(signedBy(good(), nil, f.claims(object{
		expName:             exp,
		nbfName:             time.Now().Unix() - 1,
		"iat":               time.Now().Unix() + 30, // a clock that is ahead: no rule is about iat
		azpName:             clientId,
		audName:             []string{another, clientId},
		"name":              "Pessoa Inventada",
		"email":             "pessoa@example.com",
		verifiedName:        "true",
		amrName:             []string{"passwd", "captcha"},
		levelName:           object{"level": "gold"},
		"claim_of_no_rules": 1,
	})))
	got, err := f.exchange()
	want := &govbr.Session{
		Sub: person, Issuer: f.issuer, ExpiresAt: exp, Name: ptr("Pessoa Inventada"), Email: ptr("pessoa@example.com"),
		EmailVerified: ptr(true), Amr: []string{"passwd", "captcha"}, Level: ptr("gold"),
	}
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Errorf("session = %+v, %v; want %+v", got, err, want)
	}
}

func TestOptionalClaims(t *testing.T) { // govbr.R7
	t.Parallel()
	f := start(t)
	for _, c := range []struct {
		change   object
		verified *bool
		level    *string
	}{
		{nil, nil, nil},
		{object{verifiedName: false}, ptr(false), nil},
		{object{verifiedName: "false"}, ptr(false), nil},
		{object{verifiedName: true}, ptr(true), nil},
		{object{verifiedName: 1, "name": 1, amrName: []int{1}, levelName: nil}, nil, nil},
		{object{verifiedName: "yes", amrName: another}, nil, nil},
		{object{levelName: object{"level": "silver"}}, nil, ptr("silver")},
	} {
		exp := time.Now().Unix() + 60
		f.serve(signedBy(good(), nil, with(f.claims(object{expName: exp}), c.change)))
		got, err := f.exchange()
		want := &govbr.Session{
			Sub: person, Issuer: f.issuer, ExpiresAt: exp, EmailVerified: c.verified, Level: c.level,
		}
		if err != nil || !reflect.DeepEqual(got, want) {
			t.Errorf("%v: session = %+v, %v; want %+v", c.change, got, err, want)
		}
	}
}

func TestBadClaimsAreRefused(t *testing.T) { // govbr.R6
	t.Parallel()
	f := start(t)
	seconds := time.Now().Unix()
	for name, change := range map[string]object{
		"wrong nonce":                      {nonceName: "nonce-2"},
		"no nonce":                         {nonceName: removed{}},
		"wrong audience":                   {audName: another},
		"no audience":                      {audName: removed{}},
		"audience list without the client": {audName: []string{another}},
		"wrong azp":                        {azpName: another},
		"null azp":                         {azpName: nil},
		"wrong issuer":                     {issName: "https://evil.example/"},
		"no issuer":                        {issName: removed{}},
		"issuer without its slash":         {issName: strings.TrimSuffix(f.issuer, "/")},
		"expired":                          {expName: seconds - 1},
		"no exp":                           {expName: removed{}},
		"null exp":                         {expName: nil},
		"exp as text":                      {expName: "9999999999"},
		"not valid yet":                    {nbfName: seconds + 60},
		"null nbf":                         {nbfName: nil},
		"no sub":                           {subName: removed{}},
		"blank sub":                        {subName: " "},
		"sub that is a number":             {subName: 191},
	} {
		f.serve(signedBy(good(), nil, f.claims(change)))
		if session, _ := f.exchange(); session != nil {
			t.Errorf("a token with %s passed", name)
		}
		_, err := f.exchange()
		wantFailure(t, err, upstream, ruleClaims, "")
	}
}

func TestBadSignaturesAreRefused(t *testing.T) { // govbr.R6
	t.Parallel()
	f := start(t)
	claims := f.claims(nil)
	head, rest, _ := strings.Cut(signedBy(good(), nil, claims), ".")
	_, signature, _ := strings.Cut(rest, ".")
	for name, token := range map[string]string{
		"alg none": input(object{algName: "none"}, claims) + ".",
		"HS256 with the public key as the secret": signedWithPublicKey(t, claims),
		rs512:              signedBy(good(), object{algName: rs512}, claims),
		"unknown kid":      signedBy(good(), object{kidName: "rsa2"}, claims),
		"no kid":           signedBy(good(), object{kidName: removed{}}, claims),
		"empty kid":        signedBy(good(), object{kidName: ""}, claims),
		"kid of a number":  signedBy(good(), object{kidName: 1}, claims),
		"another key":      signedBy(other(), nil, claims),
		"a key inside":     signedBy(other(), object{"jwk": jwkOf(other(), nil)}, claims),
		"key addresses":    signedBy(other(), object{"jku": f.issuer + "evil", "x5u": f.issuer + "evil"}, claims),
		"claims not JSON":  signedBy(good(), nil, nil),
		"changed claims":   head + "." + b64(toJSON(f.claims(object{subName: "00000000272"}))) + "." + signature,
		"no text at all":   "x",
		"an unknown crit":  signedBy(good(), object{"crit": []string{expName}}, claims),
		"no signature":     input(nil, claims) + ".",
		"no third segment": input(nil, claims),
	} {
		f.serve(token)
		session, err := f.exchange()
		if session != nil {
			t.Errorf("a token with %s passed", name)
		}
		wantFailure(t, err, upstream, ruleClaims, "")
	}
	for _, r := range f.sent() {
		if r.line != "POST /token" && r.line != "GET /jwk" {
			t.Errorf("request to %s", r.line)
		}
	}
}

func signedWithPublicKey(t *testing.T, claims object) string {
	t.Helper()
	der, err := x509.MarshalPKIXPublicKey(&good().PublicKey)
	if err != nil {
		t.Fatal(err)
	}
	text := input(object{algName: "HS256"}, claims)
	mac := hmac.New(sha256.New, pem.EncodeToMemory(&pem.Block{Type: "PUBLIC KEY", Bytes: der}))
	_, _ = io.WriteString(mac, text)
	return text + "." + b64(mac.Sum(nil))
}

func TestAKeyInsideTheTokenIsIgnored(t *testing.T) { // govbr.R6
	t.Parallel()
	f := start(t)
	f.serve(signedBy(good(), object{"jwk": jwkOf(other(), nil), "jku": f.issuer + "evil"}, f.claims(nil)))
	if _, err := f.exchange(); err != nil || len(f.sent()) != 2 {
		t.Errorf("error = %v, requests = %+v", err, f.sent())
	}
}

func TestTheKeyListIsRead(t *testing.T) { // govbr.R6
	t.Parallel()
	f := start(t)
	f.serveKeys(object{ktyName: "NEW", kidName: "x"}, jwkOf(other(), object{kidName: "rsa0"}), jwkOf(good(), nil))
	if _, err := f.exchange(); err != nil {
		t.Errorf("a list with a key of an unknown type = %v", err)
	}
	small := newKey(2047)
	for _, keys := range [][]object{
		{},
		{jwkOf(good(), object{kidName: removed{}})},
		{jwkOf(good(), object{"use": "enc"})},
		{jwkOf(good(), object{algName: rs512})},
		{jwkOf(good(), nil), jwkOf(good(), nil)},
		{{ktyName: "oct", kidName: keyName, "k": b64([]byte(another))}},
	} {
		f.serveKeys(keys...)
		_, err := f.exchange()
		wantFailure(t, err, upstream, ruleClaims, "")
	}
	for _, body := range []string{"{}", `{"keys":1}`} {
		f.jwk = canned{status: http.StatusOK, body: body}
		_, err := f.exchange()
		wantFailure(t, err, upstream, ruleClaims, "")
	}
	f.serve(signedBy(small, nil, f.claims(nil)))
	padded := b64(append(make([]byte, 64), small.N.Bytes()...))
	for _, change := range []object{nil, {"n": padded}} {
		f.serveKeys(jwkOf(small, change))
		_, err := f.exchange()
		wantFailure(t, err, upstream, ruleClaims, "")
	}
}

// With the exponent 1, the padded hash is its own signature.
func TestAKeyWithTheExponent1IsRefused(t *testing.T) {
	t.Parallel()
	f := start(t)
	text := input(nil, f.claims(nil))
	hash := sha256.Sum256([]byte(text))
	padded, err := hex.DecodeString("0001" + strings.Repeat("ff", 202) + "003031300d060960864801650304020105000420")
	if err != nil {
		t.Fatal(err)
	}
	f.serve(text + "." + b64(append(padded, hash[:]...)))
	f.serveKeys(jwkOf(good(), object{"e": "AQ"}))
	_, err = f.exchange()
	wantFailure(t, err, upstream, ruleClaims, "")
}
