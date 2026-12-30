# gov.br Login Único (`govbr`)

> **Public bodies only:** Per the official Login Único integration manual (`manual-roteiro-integracao-login-unico.servicos.gov.br`), only Brazilian public administration bodies and state-owned companies may register an application with gov.br. Private companies cannot use Login Único.

> Catalog (generated, do not edit): family `apis` · `govbr.authorizationUrl`, `govbr.exchangeCode` (consensus, cited, no contract yet)

## Functions

| Function | Kind | Signature | Options | Errors | Summary |
|---|---|---|---|---|---|
| `govbr.authorizationUrl` | `build` | `(request: GovbrAuthUrlRequest) -> GovbrAuthUrlResult` | `issuer?`, `allowInsecureLocalhost?` | `invalid_input`, `invalid_argument` | Builds an OIDC Authorization Code + PKCE (`S256`) URL for gov.br Login Único |
| `govbr.exchangeCode` | `fetch` | `(request: GovbrExchangeRequest) -> GovbrSession` | `issuer?`, `allowInsecureLocalhost?`, `now?` | `invalid_input`, `invalid_argument`, `network` | Exchanges an authorization code + PKCE verifier at `/token`, verifies the RS256 `id_token` against `/jwk`, and returns verified claims |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `govbr.R1` | `issuer` defaults to `https://sso.acesso.gov.br` (or `https://sso.staging.acesso.gov.br` for staging). Non-HTTPS issuers are rejected with `invalid_argument` unless `allowInsecureLocalhost` is `true` and the host is `127.0.0.1` or `localhost`. | authorizationUrl, exchangeCode | Login Único OIDC Manual / DEC-600 | official | cited |
| `govbr.R2` | `authorizationUrl` requires non-empty `clientId`, `redirectUri`, `scope`, `state`, `nonce`, and `codeChallenge` (PKCE `S256`). | authorizationUrl | RFC 7636 / Login Único Manual | official | cited |
| `govbr.R3` | `exchangeCode` sends `grant_type=authorization_code`, `code`, `redirect_uri`, and `code_verifier` with HTTP Basic auth (`clientId:clientSecret`); `clientSecret`, `code`, `codeVerifier`, and raw tokens are never logged or included in error messages. | exchangeCode | RFC 6749 / DEC-600 | official | cited |
| `govbr.R4` | `id_token` signature must verify as RS256 against a key from `<issuer>/jwk` matching `kid`, with `iss == issuer`, `aud == clientId`, `nonce == expectedNonce`, and `exp > now`; `alg: "none"` or mismatched claims fail closed with `invalid_input`. | exchangeCode | OpenID Connect Core 1.0 / DEC-600 | official | cited |
| `govbr.R5` | The local test fake server (`brasili govbr fake-server`) binds only to `127.0.0.1`, generates a fresh ephemeral RSA-2048 key in memory on each start, and emits `iss: "http://127.0.0.1:<port>"` so production clients cannot trust it by accident. | fake-server | DEC-600 | convention | n/a |
