# Login Único gov.br (`govbr`)

> **Apenas órgãos públicos:** Segundo o Manual de Integração do Login Único (`manual-roteiro-integracao-login-unico.servicos.gov.br`), somente órgãos da administração pública brasileira e empresas estatais podem cadastrar aplicações no gov.br. Empresas privadas não podem usar o Login Único.

> Catálogo (gerado, não edite): família `apis` · `govbr.authorizationUrl`, `govbr.exchangeCode` (consenso, citado, sem contrato ainda)

## Funções

| Função | Tipo | Assinatura | Opções | Erros | Resumo |
|---|---|---|---|---|---|
| `govbr.authorizationUrl` | `build` | `(request: GovbrAuthUrlRequest) -> GovbrAuthUrlResult` | `issuer?`, `allowInsecureLocalhost?` | `invalid_input`, `invalid_argument` | Monta URL OIDC Authorization Code + PKCE (`S256`) para o Login Único gov.br |
| `govbr.exchangeCode` | `fetch` | `(request: GovbrExchangeRequest) -> GovbrSession` | `issuer?`, `allowInsecureLocalhost?`, `now?` | `invalid_input`, `invalid_argument`, `network` | Troca o código de autorização + verificador PKCE em `/token`, verifica o `id_token` RS256 contra `/jwk` e retorna as claims verificadas |

## Regras

| Regra | Enunciado | Aplica-se a | Fonte (id + localizador) | Proveniência | Estado |
|---|---|---|---|---|---|
| `govbr.R1` | `issuer` usa `https://sso.acesso.gov.br` por padrão (ou `https://sso.staging.acesso.gov.br` em homologação). Emissores não-HTTPS são rejeitados com `invalid_argument`, exceto quando `allowInsecureLocalhost` é `true` e o host é `127.0.0.1` ou `localhost`. | authorizationUrl, exchangeCode | Manual Login Único / DEC-600 | official | cited |
| `govbr.R2` | `authorizationUrl` exige `clientId`, `redirectUri`, `scope`, `state`, `nonce` e `codeChallenge` (PKCE `S256`) não vazios. | authorizationUrl | RFC 7636 / Manual Login Único | official | cited |
| `govbr.R3` | `exchangeCode` envia `grant_type=authorization_code`, `code`, `redirect_uri` e `code_verifier` com HTTP Basic auth (`clientId:clientSecret`); `clientSecret`, `code`, `codeVerifier` e tokens brutos nunca são registrados em log nem incluídos em mensagens de erro. | exchangeCode | RFC 6749 / DEC-600 | official | cited |
| `govbr.R4` | A assinatura do `id_token` deve ser verificada em RS256 contra chave de `<issuer>/jwk` correspondente ao `kid`, com `iss == issuer`, `aud == clientId`, `nonce == expectedNonce` e `exp > now`; `alg: "none"` ou claims divergentes falham fechado com `invalid_input`. | exchangeCode | OpenID Connect Core 1.0 / DEC-600 | official | cited |
| `govbr.R5` | O servidor fake local (`brasili govbr fake-server`) escuta apenas em `127.0.0.1`, gera chave RSA-2048 efêmera em memória a cada início e emite `iss: "http://127.0.0.1:<port>"` para que clientes de produção nunca confiem nele por acidente. | fake-server | DEC-600 | convention | n/a |
