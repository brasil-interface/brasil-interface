# Senado Federal (`senado`)

> Catalog (generated, do not edit): family `apis` · `senado.listSenators` (consensus, unconfirmed), `senado.getSenator` (consensus, unconfirmed), `senado.getMatter` (consensus, unconfirmed)

## What it is

Public data client (`apis`, no key) for the Senado Federal Dados Abertos API (DEC-510, DEC-511, DEC-512). Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); every URL and field was verified directly against `https://legis.senado.leg.br/dadosabertos` and its official XSDs on 2026-12-29 without copying code.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `senado-dados-abertos-api` | Senado Federal Dados Abertos REST API | 1 | https://legis.senado.leg.br/dadosabertos | unconfirmed | Probed live on 2026-12-29: `/senador/lista/atual.json`, `/senador/{code}.json` and `/materia/{code}.json`. Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT). |
| `senado-dados-abertos-xsd` | Senado Federal Dados Abertos XSD schemas (`DetalheParlamentarv6`, `DetalheMateriav7`) | 1 | https://legis.senado.leg.br/dadosabertos/dados/DetalheParlamentarv6.xsd | read | Fetched 2026-12-29. Confirms element types and `minOccurs="0"` on optional fields. |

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
| `senado.R4` | `getMatter` makes one GET to `{baseUrl}/dadosabertos/materia/{code}.json`. The API metadata marks this route deprecated in favor of `/dadosabertos/processo/{idProcesso}`, though it still returned HTTP 200 on 2026-12-29 (DEC-510). | getMatter | `senado-dados-abertos-api` (GET `/dadosabertos/materia/{code}.json`, live 2026-12-29) | consensus | unconfirmed |
| `senado.R5` | A success reply of `listSenators` is a JSON object with object `ListaParlamentarEmExercicio`, containing object `Parlamentares` and list `Parlamentar`. Each item is an object with `IdentificacaoParlamentar` mapped to `Senator`: `code` (`CodigoParlamentar`, string), `name` (`NomeParlamentar`, string), `fullName` (`NomeCompletoParlamentar`, string), `gender` (`SexoParlamentar`, string), `party` (`SiglaPartidoParlamentar`, optional string), `uf` (`UfParlamentar`, string), `photoUrl` (`UrlFotoParlamentar`, optional string), `pageUrl` (`UrlPaginaParlamentar`, optional string) and `email` (`EmailParlamentar`, optional string; missing on 1 of 81 senators on 2026-12-29). A missing or `null` optional field becomes none. The list keeps the service order. Any other shape or missing required field raises `upstream`. | listSenators | `senado-dados-abertos-xsd` (`DetalheParlamentarv6.xsd`); `senado-dados-abertos-api` (fixture `senadores-atual-recorte`) | consensus | unconfirmed |
| `senado.R6` | A success reply of `getSenator` is a JSON object with object `DetalheParlamentar`. If `Parlamentar` is absent or `null`, the result is none (DEC-511; live check on 2026-12-29: `/senador/999999999.json` returns HTTP 200 with metadata only). Otherwise `Parlamentar` is an object with `IdentificacaoParlamentar`, mapped to `Senator` as in `senado.R5`. Any other shape raises `upstream`. | getSenator | `senado-dados-abertos-xsd` (`DetalheParlamentarv6.xsd`); `senado-dados-abertos-api` (fixtures `senador-5672`, `senador-5257`, `senador-999999999`) | consensus | unconfirmed |
| `senado.R7` | A success reply of `getMatter` is a JSON object with object `DetalheMateria`. If `Materia` is absent or `null`, the result is none (DEC-511; live check on 2026-12-29: `/materia/999999999.json` returns HTTP 200 with metadata only). Otherwise `Materia` is an object with `IdentificacaoMateria` and optional object `DadosBasicosMateria`, mapped to `Matter`: `code` (`CodigoMateria`, string), `identification` (`DescricaoIdentificacaoMateria`, string), `subtype` (`SiglaSubtipoMateria`, string), `subtypeDescription` (`DescricaoSubtipoMateria`, string), `number` (`NumeroMateria`, string), `year` (`AnoMateria`, string), `inProgress` (`IndicadorTramitando`: `"Sim"` becomes `true`, `"Não"` becomes `false`, anything else raises `upstream`), `summary` (`DadosBasicosMateria.EmentaMateria`, optional string), `author` (`DadosBasicosMateria.Autor`, optional string) and `presentedOn` (`DadosBasicosMateria.DataApresentacao`, optional ISO date `YYYY-MM-DD`; invalid date raises `upstream`). If `DadosBasicosMateria` is absent or `null`, `summary`, `author` and `presentedOn` are none. Any other shape raises `upstream`. | getMatter | `senado-dados-abertos-xsd` (`DetalheMateriav7.xsd`); `senado-dados-abertos-api` (fixtures `materia-160000`, `materia-150000`, `materia-999999999`) | consensus | unconfirmed |
| `senado.R8` | Errors (C-ERR-2): a connection or DNS failure raises `network`; a timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from the `Retry-After` header; 404 raises `not_found`; 3xx (C-NET-6), 400, 5xx, any other non-200 status and a body outside the R5, R6 or R7 shape raise `upstream`. | listSenators, getSenator, getMatter | C-ERR-2; C-NET-6 | convention | n/a |
| `senado.R9` | GET retries at most 2 times, only on `network`, `timeout`, 502, 503 and 504, waiting 1 s and then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://legis.senado.leg.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). An unknown option or a bad value raises `invalid_argument` (field: the option name) before any request. | listSenators, getSenator, getMatter | C-NET-2; C-NET-3; C-OPT-1 | convention | n/a |
| `senado.R10` | Check order (C-SIG-12): options first, then `code`. The first failure decides the error. | getSenator, getMatter | C-SIG-12; C-OPT-1 | convention | n/a |

## Edge cases

- Missing `Parlamentar` or `Materia` on HTTP 200 returns `none` (DEC-511).
- `EmailParlamentar` is missing on 1 of 81 sitting senators (`5257`, Renzo Braz) in the 2026-12-29 live check.
- `code` of `0`, `-1`, `9007199254740992`, a string or `null` raises `invalid_argument` before any request.
- `IndicadorTramitando` accepts only `"Sim"` and `"Não"`; anything else raises `upstream`.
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

1. `DetalheMateria.Metadados.Descontinuacao` advertises `DataDepreciacao: 2025-03-18`, `DataDesativacaoCompleta: 2026-02-01` and `UrlServicoSubstituto: https://legis.senado.leg.br/dadosabertos/processo/{idProcesso}`, although `/materia/{code}.json` still returned HTTP 200 on 2026-12-29. If Senado removes `/materia/{code}.json`, a replacement function should target `/processo/{idProcesso}` in a separate decision.
2. The `senadores-atual-recorte` fixture keeps 2 of 81 sitting senators (one with email, one without).
