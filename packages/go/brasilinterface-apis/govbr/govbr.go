// Package govbr is the gov.br Login Único, for public bodies only: a production credential needs an official
// government domain (govbr.R1 to R8).
package govbr

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	// ProductionIssuer is the gov.br login. It is the default.
	ProductionIssuer = "https://sso.acesso.gov.br/"
	// StagingIssuer is the gov.br login for tests.
	StagingIssuer = "https://sso.staging.acesso.gov.br/"
	// DefaultScope is the scope of a request that sets none.
	DefaultScope = "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken"

	mebibyte     = 1 << 20
	exchangeCode = "govbr.exchangeCode"
	codeField    = "code"
	stateField   = "state"
)

var (
	localIssuer     = regexp.MustCompile(`^http://127\.0\.0\.1:([1-9]\d{0,4})/$`)
	verifierPattern = regexp.MustCompile(`^[A-Za-z0-9\-._~]{43,128}$`)
)

// Secret is a text that fmt and slog hide, on its own or in a request (govbr.R8). Convert with Secret(text) and
// string(secret). encoding/json does write it, so that a program can keep a request in the user's session: do not
// log that JSON, nor give a whole request to slog's JSON handler. The verbs %p and %w, which do not fit a text, show
// it too.
type Secret string

// Format prints a fixed text for every verb.
func (Secret) Format(f fmt.State, _ rune) {
	_, _ = f.Write([]byte("[hidden]"))
}

// LogValue is a fixed text for slog, whose JSON handler does not use fmt.
func (Secret) LogValue() slog.Value {
	return slog.StringValue("[hidden]")
}

// AuthorizationRequest is the input of AuthorizationUrl. State, Nonce and CodeVerifier are new and random for each
// login: keep them in the user's session.
type AuthorizationRequest struct {
	ClientId    string
	RedirectURI string
	State       Secret
	Nonce       Secret
	// CodeVerifier has 43 to 128 characters (govbr.R3).
	CodeVerifier Secret
	// Scope must include openid. Empty is DefaultScope.
	Scope string
	// Issuer is ProductionIssuer, StagingIssuer, or http://127.0.0.1:<port>/ for the fake server. Empty is
	// ProductionIssuer.
	Issuer string
}

// ExchangeRequest is the input of ExchangeCode.
type ExchangeRequest struct {
	ClientId     string
	ClientSecret Secret
	RedirectURI  string
	// Code and State are the ones that came back to RedirectURI.
	Code  Secret
	State Secret
	// ExpectedState, ExpectedNonce and CodeVerifier are the ones kept in the user's session.
	ExpectedState Secret
	ExpectedNonce Secret
	CodeVerifier  Secret
	// Issuer is as in AuthorizationRequest.
	Issuer string
}

// Session is who logged in. An optional value that gov.br did not send is nil.
type Session struct {
	// Sub is the CPF, as gov.br sent it.
	Sub    string `json:"sub"`
	Issuer string `json:"issuer"`
	// ExpiresAt is when the ID token ends, in seconds since 1970.
	ExpiresAt     int64    `json:"expiresAt"`
	Name          *string  `json:"name"`
	Email         *string  `json:"email"`
	EmailVerified *bool    `json:"emailVerified"`
	Amr           []string `json:"amr"`
	// Level is the account level, e.g. gold.
	Level *string `json:"level"`
}

// argument is one text a request needs.
type argument struct {
	field string
	value Secret
}

// AuthorizationUrl is the address of the gov.br login page, with PKCE (govbr.R2, govbr.R3). A nil request is an
// empty one.
func AuthorizationUrl(request *AuthorizationRequest) (string, error) {
	const function = "govbr.authorizationUrl"
	r := valueOf(request)
	issuer, err := issuerOf(function, r.Issuer)
	if err != nil {
		return "", err
	}
	scope := r.Scope
	if scope == "" {
		scope = DefaultScope
	}
	err = checkTexts(function, "govbr.R2", r.CodeVerifier, []argument{
		{"clientId", Secret(r.ClientId)},
		{"redirectUri", Secret(r.RedirectURI)},
		{stateField, r.State},
		{"nonce", r.Nonce},
	})
	if err != nil {
		return "", err
	}
	if !slices.Contains(strings.Split(scope, " "), "openid") {
		return "", client.Refuse(function, apis.KindInvalidArgument, "scope", "govbr.R2", "scope must include openid")
	}
	challenge := sha256.Sum256([]byte(r.CodeVerifier))
	return issuer + "authorize?" + url.Values{
		"response_type":         {codeField},
		"client_id":             {r.ClientId},
		"scope":                 {scope},
		"redirect_uri":          {r.RedirectURI},
		"nonce":                 {string(r.Nonce)},
		stateField:              {string(r.State)},
		"code_challenge":        {base64.RawURLEncoding.EncodeToString(challenge[:])},
		"code_challenge_method": {"S256"},
	}.Encode(), nil
}

// ExchangeCode trades the code for the ID token (govbr.R5), checks the token (govbr.R6) and returns who logged in.
// It takes the options apis.WithTimeout and apis.WithUserAgent. apis.WithBaseUrl is invalid_argument: only Issuer
// says where the client secret goes.
func ExchangeCode(ctx context.Context, request *ExchangeRequest, opts ...apis.Option) (*Session, error) {
	r := valueOf(request)
	issuer, err := issuerOf(exchangeCode, r.Issuer)
	if err != nil {
		return nil, err
	}
	c, err := clientOf(ctx, &r, issuer, opts)
	if err != nil {
		return nil, err
	}
	token, err := idToken(ctx, c, &r)
	if err != nil {
		return nil, err
	}
	keys, err := keySet(ctx, c)
	if err != nil {
		return nil, err
	}
	want := expected{issuer: issuer, clientId: r.ClientId, nonce: string(r.ExpectedNonce)}
	session, ok := sessionOf(token, keys, want)
	if !ok {
		// The errors of go-jose may carry the claims, so none goes on (govbr.R8).
		return nil, c.Error(apis.KindUpstream, "govbr.R6", "the id_token did not pass the checks")
	}
	return session, nil
}

// clientOf checks the request and the options, and is the client of the call (govbr.R3, govbr.R4).
func clientOf(ctx context.Context, r *ExchangeRequest, issuer string, opts []apis.Option) (*client.Client, error) {
	err := checkTexts(exchangeCode, "govbr.R4", r.CodeVerifier, []argument{
		{"clientId", Secret(r.ClientId)},
		{"clientSecret", r.ClientSecret},
		{"redirectUri", Secret(r.RedirectURI)},
		{codeField, r.Code},
		{stateField, r.State},
		{"expectedState", r.ExpectedState},
		{"expectedNonce", r.ExpectedNonce},
	})
	if err != nil {
		return nil, err
	}
	if client.Settings(opts).BaseURL != nil {
		return nil, client.Refuse(
			exchangeCode, apis.KindInvalidArgument, "baseUrl", "govbr.R1", "set the issuer instead",
		)
	}
	c, err := client.New(ctx, exchangeCode, issuer, opts)
	if err != nil {
		return nil, err
	}
	if r.State != r.ExpectedState {
		return nil, client.Refuse(
			exchangeCode, apis.KindInvalidInput, stateField, "govbr.R4", "state is not the one of this session",
		)
	}
	return c, nil
}

// keySet is the key list of the issuer, a JSON object (govbr.R5).
func keySet(ctx context.Context, c *client.Client) ([]byte, error) {
	reply, err := c.Send(ctx, &client.Request{Path: "/jwk", MaxBody: mebibyte})
	if err != nil {
		return nil, err
	}
	_, err = objectOf(c, reply)
	return reply.Body, err
}

// valueOf is the request p points to, or an empty one for nil.
func valueOf[T any](p *T) T {
	if p == nil {
		p = new(T)
	}
	return *p
}

// issuerOf is the issuer with its final slash (govbr.R1).
func issuerOf(function, given string) (string, error) {
	if given == "" {
		return ProductionIssuer, nil
	}
	issuer := given
	if !strings.HasSuffix(issuer, "/") {
		issuer += "/"
	}
	if issuer == ProductionIssuer || issuer == StagingIssuer {
		return issuer, nil
	}
	if m := localIssuer.FindStringSubmatch(issuer); m != nil {
		if _, err := strconv.ParseUint(m[1], 10, 16); err == nil {
			return issuer, nil
		}
	}
	return "", client.Refuse(function, apis.KindInvalidArgument, "issuer", "govbr.R1",
		"issuer must be a gov.br issuer or http://127.0.0.1:<port>/")
}

// checkTexts refuses an argument that is blank, and a verifier outside govbr.R3.
func checkTexts(function, rule string, verifier Secret, arguments []argument) error {
	for _, a := range arguments {
		if client.Trim(string(a.value)) == "" {
			return client.Refuse(function, apis.KindInvalidArgument, a.field, rule, a.field+" must not be blank")
		}
	}
	if !verifierPattern.MatchString(string(verifier)) {
		return client.Refuse(function, apis.KindInvalidArgument, "codeVerifier", "govbr.R3",
			"codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~")
	}
	return nil
}

// idToken sends the code and gives the id_token of the reply (govbr.R5).
func idToken(ctx context.Context, c *client.Client, r *ExchangeRequest) (string, error) {
	reply, err := c.Send(ctx, &client.Request{
		Path: "/token",
		Form: url.Values{
			"grant_type":    {"authorization_code"},
			codeField:       {string(r.Code)},
			"redirect_uri":  {r.RedirectURI},
			"code_verifier": {string(r.CodeVerifier)},
		},
		User:     r.ClientId,
		Password: string(r.ClientSecret),
		MaxBody:  mebibyte,
	})
	if err != nil {
		return "", err
	}
	switch reply.Status {
	case http.StatusBadRequest:
		refused := c.Error(apis.KindInvalidInput, "govbr.R5", "gov.br refused the code")
		refused.Field = codeField
		return "", refused
	case http.StatusUnauthorized, http.StatusForbidden:
		return "", c.Error(apis.KindAuth, "govbr.R5", fmt.Sprintf("HTTP %d", reply.Status))
	}
	body, err := objectOf(c, reply)
	if err != nil {
		return "", err
	}
	token, ok := body["id_token"].(string)
	if !ok {
		return "", c.Error(apis.KindUpstream, "govbr.R5", "the reply has no id_token")
	}
	return token, nil
}

// objectOf is the JSON object of a 200 reply, else upstream (govbr.R5).
func objectOf(c *client.Client, reply client.Reply) (map[string]any, error) {
	if reply.Status != http.StatusOK {
		return nil, c.Error(apis.KindUpstream, "govbr.R5", fmt.Sprintf("HTTP %d", reply.Status))
	}
	var body map[string]any
	if err := strictjson.Unmarshal(reply.Body, &body); err != nil || body == nil {
		return nil, c.Error(apis.KindUpstream, "govbr.R5", "the reply is not a JSON object")
	}
	return body, nil
}
