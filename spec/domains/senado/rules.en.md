# Senado Federal (`senado`)

> Catalog (generated, do not edit): family `apis` · `senado.listSenators` (consensus, unconfirmed), `senado.getSenator` (consensus, unconfirmed), `senado.getMatter` (consensus, unconfirmed)

## What it is

Public data client (`apis`, no key) for the Senado Federal Dados Abertos API (DEC-510, DEC-511, DEC-512). Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); every URL and field was verified directly against `https://legis.senado.leg.br/dadosabertos` and its official XSDs on 2026-12-29 without copying code.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `senado-dados-abertos-api` | Senado Federal Dados Abertos REST API | 1 | https://legis.senado.leg.br/dadosabertos | unconfirmed | Probed live on 2026-12-29: `/senador/lista/atual.json`, `/senador/{code}.json` and `/processo?codigoMateria={code}` (`Accept: application/json`; no deprecation flag in `/v3/api-docs`). Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT). |
| `senado-dados-abertos-xsd` | Senado Federal Dados Abertos XSD and OpenAPI (`DetalheParlamentarv6`, `/v3/api-docs`) | 1 | https://legis.senado.leg.br/dadosabertos/dados/DetalheParlamentarv6.xsd | read | Fetched 2026-12-29. Confirms element types and `minOccurs="0"` on optional senator fields and the `/dadosabertos/processo` schema. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `senado.listSenators` | network (`apis`) | `() -> list<Senator>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `senado.getSenator` | network (`apis`) | `(code: int) -> optional<record<Senator>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `senado.getMatter` | network (`apis`) | `(code: int) -> optional<record<Matter>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `senado.R1` | The `code` argument of `getSenator` and `getMatter` is an integer from 1 to 2^53 - 1 (9007199254740991). Any other value raises `invalid_argument` (field `code`) before any request (DEC-512, same bound as `bcbSgs.R1`). | getSenator, getMatter | C-ERR-2; DEC-512 | convention | n/a |
| `senado.R2` | `listSenators` makes one GET to `{baseUrl}/dadosabertos/senador/lista/atual.json`. | listSenators | `senado-dados-abertos-api` (GET `/dadosabertos/senador/lista/atual.json`, live 2026-12-29) | consensus | unconfirmed |
| `senado.R3` | `getSenator` makes one GET to `{baseUrl}/dadosabertos/senador/{code}.json`. | getSenator | `senado-dados-abertos-api` (GET `/dadosabertos/senador/{code}.json`, live 2026-12-29) | consensus | unconfirmed |
| `senado.R4` | `getMatter` makes one GET to `{baseUrl}/dadosabertos/processo?codigoMateria={code}` with `Accept: application/json` (DEC-510). | getMatter | `senado-dados-abertos-api` (GET `/dadosabertos/processo?codigoMateria={code}`, live 2026-12-29) | consensus | unconfirmed |
| `senado.R5` | A success reply of `listSenators` is a JSON object with object `ListaParlamentarEmExercicio`, containing object `Parlamentares` and list `Parlamentar`. Each item is an object with `IdentificacaoParlamentar` mapped to `Senator`: `code` (`CodigoParlamentar`, string), `name` (`NomeParlamentar`, string), `fullName` (`NomeCompletoParlamentar`, string), `gender` (`SexoParlamentar`, string), `party` (`SiglaPartidoParlamentar`, optional string), `uf` (`UfParlamentar`, string), `photo` (`UrlFotoParlamentar`, optional string), `page` (`UrlPaginaParlamentar`, optional string) and `email` (`EmailParlamentar`, optional string; missing on 1 of 81 senators on 2026-12-29). A missing or `null` optional field becomes none. The list keeps the service order. Any other shape or missing required field raises `upstream`. | listSenators | `senado-dados-abertos-xsd` (`DetalheParlamentarv6.xsd`); `senado-dados-abertos-api` (fixture `senadores-atual-recorte`) | consensus | unconfirmed |
| `senado.R6` | A success reply of `getSenator` is a JSON object with object `DetalheParlamentar`. If `Parlamentar` is absent or `null`, the result is none (DEC-511; live check on 2026-12-29: `/senador/999999999.json` returns HTTP 200 with metadata only). Otherwise `Parlamentar` is an object with `IdentificacaoParlamentar`, mapped to `Senator` as in `senado.R5`. Any other shape raises `upstream`. | getSenator | `senado-dados-abertos-xsd` (`DetalheParlamentarv6.xsd`); `senado-dados-abertos-api` (fixtures `senador-5672`, `senador-5257`, `senador-999999999`) | consensus | unconfirmed |
| `senado.R7` | A success reply of `getMatter` is a JSON array. An empty array (`[]`) returns none (DEC-511; live check on 2026-12-29: `/processo?codigoMateria=999999999` returns HTTP 200 `[]`). More than 1 row raises `upstream` (DEC-511; across 5,768 active matters with `tramitando=S`, there were 0 duplicate `codigoMateria` values). The single row is an object mapped to `Matter`: `id` (`id`, integer from 1 to 2^53 - 1), `code` (`codigoMateria`, integer from 1 to 2^53 - 1), `identification` (`identificacao`, string), `inProgress` (`tramitando`: `"Sim"` becomes `true`, `"Não"` becomes `false`, anything else raises `upstream`), `documentType` (`tipoDocumento`, optional string), `summary` (`ementa`, optional string), `author` (`autoria`, optional string), `presentedOn` (`dataApresentacao`, optional ISO date `YYYY-MM-DD`; invalid date raises `upstream`), `currentStatus` (`situacaoAtual`, optional string; missing on 60 of 5,768 active matters) and `document` (`urlDocumento`, optional string; missing on 273 of 5,768 active matters). A missing or `null` optional field becomes none. Any other shape raises `upstream`. | getMatter | `senado-dados-abertos-xsd` (`/v3/api-docs` schema `processo`); `senado-dados-abertos-api` (fixtures `materia-160000`, `materia-150000`, `materia-999999999`) | consensus | unconfirmed |
| `senado.R8` | Errors (C-ERR-2): a connection or DNS failure raises `network`; a timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from the `Retry-After` header; 404 raises `not_found`; 3xx (C-NET-6), 400, 5xx, any other status outside 2xx and a body outside the R5, R6 or R7 shape raise `upstream`. | listSenators, getSenator, getMatter | C-ERR-2; C-NET-6 | convention | n/a |
| `senado.R9` | GET retries at most 2 times, only on `network`, `timeout`, 502, 503 and 504, waiting 1 s and then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://legis.senado.leg.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). An unknown option or a bad value raises `invalid_argument` (field: the option name) before any request. | listSenators, getSenator, getMatter | C-NET-2; C-NET-3; C-OPT-1 | convention | n/a |
| `senado.R10` | Check order (C-SIG-12): options first, then `code`. The first failure decides the error. | getSenator, getMatter | C-SIG-12; C-OPT-1 | convention | n/a |

## Edge cases

- Missing `Parlamentar` on HTTP 200 (`getSenator`) or `[]` on HTTP 200 (`getMatter`) returns `none` (DEC-511).
- More than 1 row from `/dadosabertos/processo?codigoMateria={code}` raises `upstream` (DEC-511).
- `EmailParlamentar` is missing on 1 of 81 sitting senators (`5257`, Renzo Braz) in the 2026-12-29 live check.
- `code` of `0`, `-1`, `9007199254740992`, a string or `null` raises `invalid_argument` before any request.
- `tramitando` accepts only `"Sim"` and `"Não"`; anything else raises `upstream`.
- `Senator` omits `DataNascimento`, `Naturalidade` and `EnderecoParlamentar` (DEC-512).

## Examples

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `()` | listSenators | `[Senator(5672), Senator(5257)]` | R2, R5 | derived | fixture `senadores-atual-recorte` |
| `5672` | getSenator | `Senator(5672)` | R3, R6 | derived | fixture `senador-5672` |
| `5257` | getSenator | `Senator(5257, email: null)` | R3, R6 | derived | fixture `senador-5257` |
| `999999999` | getSenator | `null` | R3, R6 | derived | fixture `senador-999999999` |
| `160000` | getMatter | `Matter(160000, inProgress: true)` | R4, R7 | derived | fixture `materia-160000` |
| `150000` | getMatter | `Matter(150000, inProgress: false)` | R4, R7 | derived | fixture `materia-150000` |
| `999999999` | getMatter | `null` | R4, R7 | derived | fixture `materia-999999999` |

## Open points

1. The `senadores-atual-recorte` fixture keeps 2 of 81 sitting senators (one with email, one without).
