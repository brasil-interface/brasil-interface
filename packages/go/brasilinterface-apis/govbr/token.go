package govbr

import (
	"crypto/rsa"
	"encoding/json"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
	"github.com/go-jose/go-jose/v4"
	"github.com/go-jose/go-jose/v4/jwt"
)

const minKeyBits = 2048

// expected is what the claims of a token must match (govbr.R6).
type expected struct {
	issuer, clientId, nonce string
}

// sessionOf is the session of a token that passes every check of govbr.R6, or false.
func sessionOf(token string, keySet []byte, want expected) (*Session, bool) {
	parsed, err := jwt.ParseSigned(token, []jose.SignatureAlgorithm{jose.RS256})
	if err != nil {
		return nil, false
	}
	key := keyOf(keySet, parsed.Headers[0].KeyID)
	if key == nil {
		return nil, false
	}
	var claims jwt.Claims
	var all map[string]any
	if parsed.Claims(key, &claims, &all) != nil || !valid(&claims, all, want) {
		return nil, false
	}
	return &Session{
		Sub:           claims.Subject,
		Issuer:        want.issuer,
		ExpiresAt:     int64(*claims.Expiry),
		Name:          optional[string](all["name"]),
		Email:         optional[string](all["email"]),
		EmailVerified: verified(all["email_verified"]),
		Amr:           texts(all["amr"]),
		Level:         level(all["reliability_info"]),
	}, true
}

// valid reports whether the claims pass govbr.R6. go-jose checks iss, aud, exp and nbf, but takes a token with no
// exp, reads a null nbf as none, and refuses a future iat, which is no rule here.
func valid(claims *jwt.Claims, all map[string]any, want expected) bool {
	claims.IssuedAt = nil
	match := jwt.Expected{Issuer: want.issuer, AnyAudience: jwt.Audience{want.clientId}}
	_, hasNbf := all["nbf"]
	azp, hasAzp := all["azp"]
	return claims.ValidateWithLeeway(match, 0) == nil && claims.Expiry != nil &&
		(!hasNbf || claims.NotBefore != nil) && (!hasAzp || azp == want.clientId) &&
		all["nonce"] == want.nonce && client.Trim(claims.Subject) != ""
}

// keyOf is the one RSA key for RS256 signatures that kid names in a key list, when it has at least 2048 bits, or nil.
// The keys are read one by one, because go-jose refuses a whole list for one key of a type it does not know.
func keyOf(keySet []byte, kid string) *rsa.PublicKey {
	var list struct {
		Keys []json.RawMessage `json:"keys"`
	}
	if kid == "" || strictjson.Unmarshal(keySet, &list) != nil {
		return nil
	}
	var found []*rsa.PublicKey
	for _, raw := range list.Keys {
		if key := signingKey(raw, kid); key != nil {
			found = append(found, key)
		}
	}
	if len(found) != 1 || found[0].N.BitLen() < minKeyBits {
		return nil
	}
	return found[0]
}

// signingKey is the key in raw when it is named kid and is for RS256 signatures, or nil.
func signingKey(raw []byte, kid string) *rsa.PublicKey {
	var key jose.JSONWebKey
	if key.UnmarshalJSON(raw) != nil || key.KeyID != kid || !slices.Contains([]string{"", "sig"}, key.Use) ||
		!slices.Contains([]string{"", string(jose.RS256)}, key.Algorithm) {
		return nil
	}
	public, ok := key.Key.(*rsa.PublicKey)
	if !ok {
		return nil
	}
	return public
}

// optional is a claim of type T, or nil when it is absent or of another type (govbr.R7).
func optional[T any](claim any) *T {
	v, ok := claim.(T)
	if !ok {
		return nil
	}
	return &v
}

// verified reads email_verified. The guide shows the text "true" where OpenID Connect has a boolean (govbr.R7).
func verified(claim any) *bool {
	if text, ok := claim.(string); ok && (text == "true" || text == "false") {
		claim = text == "true"
	}
	return optional[bool](claim)
}

// level is reliability_info.level.
func level(reliability any) *string {
	info, ok := reliability.(map[string]any)
	if !ok {
		return nil
	}
	return optional[string](info["level"])
}

// texts is a list of texts, or nil for anything else.
func texts(claim any) []string {
	list, ok := claim.([]any)
	if !ok {
		return nil
	}
	out := make([]string, 0, len(list))
	for _, item := range list {
		text, ok := item.(string)
		if !ok {
			return nil
		}
		out = append(out, text)
	}
	return out
}
