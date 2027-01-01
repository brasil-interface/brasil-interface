package govbr_test

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"reflect"
	"strings"
	"testing"
	"time"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/govbr"
)

func login() *govbr.AuthorizationRequest {
	return &govbr.AuthorizationRequest{
		ClientId: clientId, RedirectURI: redirect + "?a=1&b=2",
		State: stateText, Nonce: nonceText, CodeVerifier: verifier,
	}
}

func TestAuthorizationUrlHasTheChallengeAndNotTheVerifier(t *testing.T) {
	t.Parallel()
	text, err := govbr.AuthorizationUrl(login())
	root, query, _ := strings.Cut(text, "?")
	if err != nil || root != "https://sso.acesso.gov.br/authorize" || strings.Contains(text, verifier) {
		t.Fatalf("url = %s, %v", text, err)
	}
	challenge := sha256.Sum256([]byte(verifier))
	want := url.Values{
		"response_type":         {"code"},
		"client_id":             {clientId},
		"scope":                 {"openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken"},
		"redirect_uri":          {redirect + "?a=1&b=2"},
		nonceName:               {nonceText},
		"state":                 {stateText},
		"code_challenge":        {b64(challenge[:])},
		"code_challenge_method": {"S256"},
	}
	if got := queryOf(t, query); !reflect.DeepEqual(got, want) {
		t.Errorf("query = %v; want %v", got, want)
	}
}

func TestAuthorizationUrlComputesTheChallengeOfRFC7636(t *testing.T) { // appendix B
	t.Parallel()
	r := login()
	r.CodeVerifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
	text, err := govbr.AuthorizationUrl(r)
	if err != nil || !strings.Contains(text, "code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&") {
		t.Errorf("url = %s, %v", text, err)
	}
}

func TestAuthorizationUrlTakesTheClosedListOfIssuers(t *testing.T) {
	t.Parallel()
	for given, root := range map[string]string{
		"":                       govbr.ProductionIssuer,
		govbr.StagingIssuer:      govbr.StagingIssuer,
		"http://127.0.0.1:8080":  "http://127.0.0.1:8080/",
		"http://127.0.0.1:65535": "http://127.0.0.1:65535/",
		strings.TrimSuffix(govbr.StagingIssuer, "/"): govbr.StagingIssuer,
	} {
		r := login()
		r.Issuer = given
		text, err := govbr.AuthorizationUrl(r)
		if err != nil || !strings.HasPrefix(text, root+"authorize?") {
			t.Errorf("issuer %q = %s, %v; want %s", given, text, err, root)
		}
	}
}

func TestOtherIssuersAreRefused(t *testing.T) {
	t.Parallel()
	for _, given := range []string{
		" ",
		"http://sso.acesso.gov.br/",
		"https://sso.acesso.gov.br//",
		"https://sso.acesso.gov.br/\n",
		"https://sso.acesso.gov.br.evil.example/",
		"https://user@sso.acesso.gov.br/",
		"http://localhost:8080/",
		"http://127.0.0.1/",
		"http://127.0.0.1:0/",
		"http://127.0.0.1:65536/",
		"http://127.0.0.1:8080@evil.example/",
		"http://127.0.0.1:8080/x/",
		"https://127.0.0.1:8080/",
	} {
		r := login()
		r.Issuer = given
		_, err := govbr.AuthorizationUrl(r)
		wantFailure(t, err, badCall, ruleIssuer, issuerName)
		_, err = govbr.ExchangeCode(context.Background(), &govbr.ExchangeRequest{Issuer: given})
		wantFailure(t, err, badCall, ruleIssuer, issuerName)
	}
}

func TestAuthorizationUrlRefusesABadValue(t *testing.T) {
	t.Parallel()
	_, err := govbr.AuthorizationUrl(nil)
	wantFailure(t, err, badCall, ruleLogin, "clientId")
	for _, c := range []struct {
		change      func(*govbr.AuthorizationRequest)
		rule, field string
	}{
		{func(r *govbr.AuthorizationRequest) { r.ClientId = " " }, ruleLogin, "clientId"},
		{func(r *govbr.AuthorizationRequest) { r.RedirectURI = "" }, ruleLogin, "redirectUri"},
		{func(r *govbr.AuthorizationRequest) { r.State = "" }, ruleLogin, stateName},
		{func(r *govbr.AuthorizationRequest) { r.Nonce = "" }, ruleLogin, nonceName},
		{func(r *govbr.AuthorizationRequest) { r.Scope = "email openid2" }, ruleLogin, "scope"},
		{func(r *govbr.AuthorizationRequest) { r.CodeVerifier = "" }, ruleVerifier, verifierName},
		{func(r *govbr.AuthorizationRequest) { r.CodeVerifier = shortVerifier(42) }, ruleVerifier, verifierName},
		{func(r *govbr.AuthorizationRequest) { r.CodeVerifier = shortVerifier(129) }, ruleVerifier, verifierName},
		{func(r *govbr.AuthorizationRequest) { r.CodeVerifier = shortVerifier(43) + "+" }, ruleVerifier, verifierName},
	} {
		r := login()
		c.change(r)
		_, err := govbr.AuthorizationUrl(r)
		wantFailure(t, err, badCall, c.rule, c.field)
	}
}

func shortVerifier(size int) govbr.Secret {
	return govbr.Secret(strings.Repeat("a", size))
}

func TestARequestPrintsNoSecret(t *testing.T) { // govbr.R8
	t.Parallel()
	r, e := login(), (&fake{}).request()
	for _, verb := range []string{"%v", "%+v", "%#v", "%s", "%q", "%x", "%d"} {
		shown := fmt.Sprintf(strings.Repeat(verb+" ", 5), *r, r, *e, e, e.Code)
		wantNoSecret(t, shown)
		if !strings.Contains(shown, "[hidden]") {
			t.Errorf("%s = %s", verb, shown)
		}
	}
	wantNoSecret(t, fmt.Sprintln(*r, r, *e, e))
	var log strings.Builder
	slog.New(slog.NewJSONHandler(&log, nil)).Info("login", codeName, e.Code)
	slog.New(slog.NewTextHandler(&log, nil)).Info("login", codeName, e.Code, "request", e)
	wantNoSecret(t, log.String())
}

func TestExchangeCodeSendsTheCodeOnce(t *testing.T) {
	t.Parallel()
	f := start(t)
	r := f.request()
	r.Issuer = strings.TrimSuffix(f.issuer, "/")
	if _, err := govbr.ExchangeCode(context.Background(), r); err != nil {
		t.Fatal(err)
	}
	got := f.sent()
	if len(got) != 2 || got[0].line != "POST /token" || got[1] != (seen{line: "GET /jwk"}) {
		t.Fatalf("requests = %+v", got)
	}
	basic := "Basic " + base64.StdEncoding.EncodeToString([]byte(clientId+":"+secret))
	if got[0].authorization != basic || got[0].contentType != "application/x-www-form-urlencoded" {
		t.Errorf("headers = %+v", got[0])
	}
	want := url.Values{
		"grant_type": {"authorization_code"}, "code": {code}, "redirect_uri": {redirect}, "code_verifier": {verifier},
	}
	if form := queryOf(t, got[0].body); !reflect.DeepEqual(form, want) {
		t.Errorf("form = %v; want %v", form, want)
	}
}

func TestExchangeCodeRefusesABadCallBeforeAnyRequest(t *testing.T) {
	t.Parallel()
	f := start(t)
	for _, c := range []struct {
		change            func(*govbr.ExchangeRequest)
		kind, rule, field string
	}{
		{func(r *govbr.ExchangeRequest) { r.State = "state-2" }, badInput, ruleCall, stateName},
		{func(r *govbr.ExchangeRequest) { r.ClientId = "" }, badCall, ruleCall, "clientId"},
		{func(r *govbr.ExchangeRequest) { r.ClientSecret = "" }, badCall, ruleCall, "clientSecret"},
		{func(r *govbr.ExchangeRequest) { r.RedirectURI = "" }, badCall, ruleCall, "redirectUri"},
		{func(r *govbr.ExchangeRequest) { r.Code = "\t" }, badCall, ruleCall, codeName},
		{func(r *govbr.ExchangeRequest) { r.State = "" }, badCall, ruleCall, stateName},
		{func(r *govbr.ExchangeRequest) { r.ExpectedState = "" }, badCall, ruleCall, "expectedState"},
		{func(r *govbr.ExchangeRequest) { r.ExpectedNonce = "" }, badCall, ruleCall, "expectedNonce"},
		{func(r *govbr.ExchangeRequest) { r.CodeVerifier = "" }, badCall, ruleVerifier, verifierName},
	} {
		r := f.request()
		c.change(r)
		_, err := govbr.ExchangeCode(context.Background(), r)
		wantFailure(t, err, c.kind, c.rule, c.field)
	}
	_, err := govbr.ExchangeCode(context.Background(), f.request(), apis.WithTimeout(0))
	wantFailure(t, err, badCall, "C-NET-2", "timeout")
	_, err = govbr.ExchangeCode(context.Background(), f.request(), apis.WithBaseUrl("https://evil.example"))
	wantFailure(t, err, badCall, ruleIssuer, "baseUrl")
	if len(f.sent()) != 0 {
		t.Errorf("requests = %+v; want none", f.sent())
	}
}

func TestExchangeCodeMapsTheStatusOfTheTokenAddress(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		status            int
		kind, rule, field string
	}{
		{http.StatusBadRequest, badInput, ruleReply, codeName},
		{http.StatusUnauthorized, "auth", ruleReply, ""},
		{http.StatusForbidden, "auth", ruleReply, ""},
		{http.StatusCreated, upstream, ruleReply, ""},
		{http.StatusTemporaryRedirect, upstream, ruleReply, ""},
		{http.StatusNotFound, upstream, ruleReply, ""},
		{http.StatusTooManyRequests, "rate_limited", transport, ""},
		{http.StatusServiceUnavailable, upstream, ruleReply, ""},
	} {
		f := start(t)
		f.token.status = c.status
		f.token.location = f.issuer + "elsewhere"
		_, err := f.exchange()
		wantFailure(t, err, c.kind, c.rule, c.field)
		if len(f.sent()) != 1 {
			t.Errorf("HTTP %d: requests = %+v; want one", c.status, f.sent())
		}
	}
}

func TestExchangeCodeRefusesATokenReplyOfTheWrongShape(t *testing.T) {
	t.Parallel()
	lone := `{"id_token":"x","y":"\ud800"}`                                                    // DEC-801
	deep := `{"id_token":"x","y":` + strings.Repeat("[", 100) + strings.Repeat("]", 100) + "}" // DEC-800
	for _, body := range []string{"", "null", "[]", "{}", `{"id_token":1}`, `{"ID_TOKEN":"x"}`, lone, deep} {
		f := start(t)
		f.token.body = body
		_, err := f.exchange()
		wantFailure(t, err, upstream, ruleReply, "")
	}
}

func TestExchangeCodeRefusesAReplyOver1MiB(t *testing.T) {
	t.Parallel()
	f := start(t)
	size := 1<<20 - len(f.token.body)
	f.token.body += strings.Repeat(" ", size)
	if _, err := f.exchange(); err != nil {
		t.Errorf("a reply of 1 MiB = %v", err)
	}
	f.token.body += " "
	_, err := f.exchange()
	wantFailure(t, err, upstream, transport, "")
}

func TestExchangeCodeFailsWithTheKeyAddress(t *testing.T) {
	t.Parallel()
	f := start(t)
	f.jwk = canned{status: http.StatusInternalServerError}
	_, err := f.exchange()
	wantFailure(t, err, upstream, ruleReply, "")
	f.jwk = canned{status: http.StatusOK, body: strings.Repeat(" ", 1<<20+1)}
	_, err = f.exchange()
	wantFailure(t, err, upstream, transport, "")
}

func TestExchangeCodeWithNoReply(t *testing.T) {
	t.Parallel()
	f := start(t)
	r := f.request()
	r.Issuer = "http://127.0.0.1:1/"
	_, err := govbr.ExchangeCode(context.Background(), r)
	wantFailure(t, err, "network", transport, "")
	f.token.wait = 5 * time.Second
	_, err = govbr.ExchangeCode(context.Background(), f.request(), apis.WithTimeout(50*time.Millisecond))
	wantFailure(t, err, "timeout", transport, "")
}
