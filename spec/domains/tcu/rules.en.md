# TCU (`tcu`)

> Catalog (generated, do not edit): family `apis` · `tcu.listRulings` (consensus, read), `tcu.listDebarredCompanies` (consensus, read)

## What it is

Network client (`apis`, no key) for public data from Brazil's Federal Court of Accounts (Tribunal de Contas da União, TCU): rulings (`listRulings`) and debarred legal entities (`listDebarredCompanies`). Endpoint discovery reference: `github.com/Mcp-Brasil/mcp-brasil` (MIT), no code copied; all URLs and fields were verified directly against official TCU documentation and live APIs (DEC-540, DEC-541).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `tcu-webservices-docs` | Webservices TCU — Portal de Dados Abertos | 1 | https://sites.tcu.gov.br/dados-abertos/webservices-tcu/ | read | Official documentation for `acordao/recupera-acordaos` (GET) and `publico/responsaveis-inidoneos` (POST). Read 2026-12-29. |
| `tcu-dados-abertos-acordaos` | TCU Dados Abertos — recupera-acordaos API | 1 | https://dados-abertos.apps.tcu.gov.br/api/acordao/recupera-acordaos | read | Live sample on 2026-12-29 (20 rows). Differs from docs: uses `urlArquivoPdf` (not `urlArquivoPDF`) and includes `numeroAta`. |
| `tcu-certidoes-inidoneos` | TCU Certidões — responsaveis-inidoneos API | 1 | https://certidoes.apps.tcu.gov.br/api/publico/responsaveis-inidoneos | read | Live POST check on 2026-12-29 (120 rows: 119 CNPJ, 1 CPF; GET returns 405). `numeroRegistro`, `municipio`, and `uf` can be `null`. |
| `mcp-brasil-tcu` | Mcp-Brasil/mcp-brasil (MIT) — TCU endpoint discovery reference | 2 | https://github.com/Mcp-Brasil/mcp-brasil | read | Reference only for endpoint discovery; no code copied. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `tcu.listRulings` | network (`apis`) | `(offset: int, limit: int, options?) -> list<Ruling>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `tcu.listDebarredCompanies` | network (`apis`) | `(options?) -> list<DebarredCompany>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `tcu.R1` | `offset` is an integer (any other type, booleans included, raises `invalid_input`, field `offset`). Below 0 or above 2^53 - 1 (9007199254740991) raises `invalid_argument` (field `offset`). | listRulings | C-ERR-2, DEC-541 | convention | n/a |
| `tcu.R2` | `limit` is an integer (any other type, booleans included, raises `invalid_input`, field `limit`). Outside 1 to 100 raises `invalid_argument` (field `limit`, DEC-541). | listRulings | C-ERR-2, DEC-541 | convention | n/a |
| `tcu.R3` | `listRulings` makes one GET to `{baseUrl}/api/acordao/recupera-acordaos?inicio={offset}&quantidade={limit}`. A success reply is a JSON array. Each item becomes a `Ruling`: `key` (`key`), `type` (`tipo`), `year` (`anoAcordao`), `title` (`titulo`), `number` (`numeroAcordao`), `minutesNumber` (`numeroAta`, text or none), `panel` (`colegiado`), `sessionDate` (`dataSessao`, `DD/MM/YYYY` converted to ISO date `YYYY-MM-DD`, C-SIG-10), `rapporteur` (`relator`), `status` (`situacao`), `summary` (`sumario`, text or none), `file` (`urlArquivo`, text or none), `pdf` (`urlArquivoPdf`, text or none; the live reply uses `Pdf`, not `PDF`, DEC-541) and `link` (`urlAcordao`, text or none). A missing key, wrong type or invalid date raises `upstream`. | listRulings | `tcu-webservices-docs` (Consultar Acórdãos); `tcu-dados-abertos-acordaos` (live sample 2026-12-29) | consensus | read |
| `tcu.R4` | The list from `listRulings` keeps the service order. An empty array (`[]`) returns `[]` (C-NULL-2). | listRulings | C-NULL-2 | convention | n/a |
| `tcu.R5` | In `listRulings`: GET retries at most 2 times, only on `network`, `timeout`, 502, 503 and 504, waiting 1 s and then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://dados-abertos.apps.tcu.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). 429 raises `rate_limited` with `retryAfter`; 404 raises `not_found`; 3xx (C-NET-6), 400, 5xx and malformed bodies raise `upstream`. | listRulings | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `tcu.R6` | `listDebarredCompanies` makes one POST to `{baseUrl}/api/publico/responsaveis-inidoneos` with JSON body `{}` and header `Content-Type: application/json`, with no retry (C-NET-3, DEC-540). The legacy GET endpoints (`/api/licitantes-inidoneos/recupera-licitantes-inidoneos` and `/ords/condenacao/consulta/inidoneos`) returned HTTP 404 on 2026-12-29. | listDebarredCompanies | `tcu-webservices-docs` (Webservice REST para Licitantes Inidôneos); `tcu-certidoes-inidoneos` (live POST check 2026-12-29); `mcp-brasil-tcu` (reference) | consensus | read |
| `tcu.R7` | A success reply from `listDebarredCompanies` is a JSON array. Each item must have `tipoRegistro` as a string. To avoid exposing private-citizen data (DEC-540), only items with `tipoRegistro == "CNPJ"` are returned, in service order; other types are skipped. Each CNPJ item becomes a `DebarredCompany`: `caseNumber` (`numeroProcessoFormatado`), `name` (`nome`), `cnpj` (`numeroRegistro`, text or none), `municipality` (`municipio`, text or none), `state` (`uf`, text or none), `rulingNumber` (`numeroAcordaoFormatado`), `rulingDate` (`dataAcordao`, ISO), `finalJudgmentDate` (`dataTransitoEmJulgado`, ISO), `sanctionEndDate` (`dataFinalSancao`, ISO), `deliberations` (`linkDeliberacoesProcesso`) and `tracking` (`linkAcompanhamentoProcesso`). Dates arrive as `DD/MM/YYYY` and are converted to `YYYY-MM-DD` (C-SIG-10). A missing key, wrong type or invalid date raises `upstream`. | listDebarredCompanies | `tcu-webservices-docs`; `tcu-certidoes-inidoneos` (live sample 2026-12-29) | consensus | read |
| `tcu.R8` | In `listDebarredCompanies`: POST does not retry (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://certidoes.apps.tcu.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). 429 raises `rate_limited` with `retryAfter`; 404 raises `not_found`; 3xx (C-NET-6), 400, 5xx and malformed bodies raise `upstream`. | listDebarredCompanies | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `tcu.R9` | Check order (C-SIG-12): options first, then `offset`, then `limit`. The first failure decides the error. | listRulings | C-SIG-12 | convention | n/a |

## Edge cases

- Legacy GET endpoints (`/api/licitantes-inidoneos/recupera-licitantes-inidoneos` and `/ords/condenacao/consulta/inidoneos`) return 404.
- `GET` on `/api/publico/responsaveis-inidoneos` returns 405; the official method is `POST`.
- `listDebarredCompanies` skips non-CNPJ rows to avoid returning private-citizen data (CPF / natural persons).
- The debarred-companies fixture uses strictly synthetic data (no CPF numbers or natural-person names).

## Examples

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `0, 1` | listRulings | list with 1 ruling (`ACORDAO-COMPLETO-0000001`) | R3, R4 | derived | fixture `acordaos-recorte` |
| `999999, 1` | listRulings | `[]` | R4 | derived | fixture `acordaos-vazio` |
| `-1, 10` | listRulings | error `invalid_argument` | R1 | convention | no request |
| `0, 0` | listRulings | error `invalid_argument` | R2 | convention | no request |
| `0, 101` | listRulings | error `invalid_argument` | R2 | convention | no request |
| `"0", 10` | listRulings | error `invalid_input` | R1 | convention | no request |
| `0, "10"` | listRulings | error `invalid_input` | R2 | convention | no request |
| `0, 10, options {"timeout": 0}` | listRulings | error `invalid_argument` | R5 | convention | no request |
| `-1, 10, options {"timeout": 0}` | listRulings | error `invalid_argument` | R5, R9 | convention | no request |
| `0, 10, options {"mode": "strict"}` | listRulings | error `invalid_argument` | R5 | convention | no request |
| `` | listDebarredCompanies | list with 2 CNPJ companies (synthetic CPF row skipped) | R6, R7 | derived | fixture `inidoneos-pj-sintetico` |
| `options {"timeout": 0}` | listDebarredCompanies | error `invalid_argument` | R8 | convention | no request |
| `options {"mode": "strict"}` | listDebarredCompanies | error `invalid_argument` | R8 | convention | no request |

## Open points

1. The rulings endpoint (`dados-abertos.apps.tcu.gov.br`) enforces tight rate limiting (`429 Too Many Requests` without `Retry-After`) and may be unavailable from 20:00 to 21:00 BRT per official docs.
