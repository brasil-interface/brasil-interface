# TransfereGov (`transferegov`)

> Catalog (generated, do not edit): family `apis` · `transferegov.listActionPlans` (official, read)

## What it is

TransfereGov exposes public data for special transfers (*Transferências Especiais* / *Emendas PIX*, Constitutional Amendment 105/2019, art. 166-A) through a PostgREST 11.2.0 API. `listActionPlans` returns paged action plans without bank, branch or account fields (DEC-665, DEC-666, DEC-667, DEC-668). It is a network client (`apis`), no key. Endpoint discovery credited to `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code copied.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `transferegov-especiais-openapi` | TransfereGov Transferências Especiais OpenAPI (PostgREST 11.2.0) | 1 | https://api.transferegov.gestao.gov.br/transferenciasespeciais/ | read | Official OpenAPI schema for `/transferenciasespeciais/plano_acao_especial` (EC 105/2019, art. 166-A). Subset saved on 2026-12-30. Endpoint discovery credited to `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code copied. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `transferegov.listActionPlans` | network (`apis`) | `(query: ActionPlanQuery, options?) -> ActionPlanPage` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `transferegov.R1` | `query` is an `ActionPlanQuery` object (any other value, including `null`, raises `invalid_argument`, field `query`). An unknown key raises `invalid_argument` (field: the unknown key, C-OPT-1). `year`: absent or `null` means no filter; otherwise it must be a whole number (not a boolean, string or fraction) from 2020 to 9999, else `invalid_argument` (field `year`). `beneficiaryCnpj`: absent or `null` means no filter; otherwise it must be valid text (C-NORM-1) of at most 256 code points before trim (C-NORM-8); trimmed (C-NORM-2), with `.`, `/`, `-` and ASCII space removed (C-NORM-3) and ASCII letters uppercased (C-NORM-5), it must match `^[0-9A-Z]{12}[0-9]{2}$` (numeric or alphanumeric shape, DEC-668), else `invalid_argument` (field `beneficiaryCnpj`). `page`: absent or `null` defaults to 1; otherwise it must be a whole number from 1 to 1000000, else `invalid_argument` (field `page`). | listActionPlans | C-OPT-1, C-NORM-1, C-NORM-2, C-NORM-3, C-NORM-5, C-NORM-8, DEC-666, DEC-668 | convention | n/a |
| `transferegov.R2` | `listActionPlans` makes one GET to `{baseUrl}/transferenciasespeciais/plano_acao_especial` with parameters in this fixed order: `select` with exactly the 20 non-bank columns (excluding the 7 bank, branch and account columns `codigo_banco_plano_acao`, `codigo_situacao_dado_bancario_plano_acao`, `nome_banco_plano_acao`, `numero_agencia_plano_acao`, `dv_agencia_plano_acao`, `numero_conta_plano_acao` and `dv_conta_plano_acao`, DEC-665), optional `ano_plano_acao=eq.<year>`, optional `cnpj_beneficiario_plano_acao=eq.<cnpj>`, `order=id_plano_acao.asc`, `limit=101` and `offset=<(page - 1) * 100>`. | listActionPlans | `transferegov-especiais-openapi` (paths./plano_acao_especial and definitions.plano_acao_especial); DEC-665, DEC-667 | official | read |
| `transferegov.R3` | A success reply is a JSON array of objects. Each item becomes an `ActionPlan` with all 20 declared fields (a missing key or wrong type raises `upstream`). Only `policyAreas` (`codigo_descricao_areas_politicas_publicas_plano_acao`), `budgetDescription` (`descricao_programacao_orcamentaria_plano_acao`) and `impedimentReason` (`motivo_impedimento_plano_acao`) may be `null` (checked live on 2026-12-30). `currentExpenseAmount` (`valor_custeio_plano_acao`) and `investmentAmount` (`valor_investimento_plano_acao`) are `decimal` (the JSON number text without trailing fraction zeros or trailing dot; an exponent raises `upstream`). Integer fields (`id`, `year`, `amendmentSequence`, `programId`) must be whole JSON numbers in `[0, 9007199254740991]` (`12.0` gives 12; negative, fractional, exponent or above the bound raises `upstream`). A whole-number field that arrives as `-0` raises `upstream`. A decimal that arrives as `-0` or `-0.0` is `-0`. | listActionPlans | `transferegov-especiais-openapi` (definitions.plano_acao_especial.properties) | official | read |
| `transferegov.R4` | Lookahead paging (DEC-667): the client requests `limit=101` and `offset=(page - 1) * 100`. If the reply has more than 100 rows, `hasMore` is `true` and `items` contains the first 100; otherwise `hasMore` is `false` and `items` contains every returned row. | listActionPlans | DEC-667 | convention | n/a |
| `transferegov.R5` | A query with no matches (or `offset` past the end) returns HTTP 200 `[]`, becoming `{ items: [], hasMore: false }` (C-NULL-2). Verified live on 2026-12-30. | listActionPlans | `transferegov-especiais-openapi` (paths./plano_acao_especial.get.responses.200); C-NULL-2 | official | read |
| `transferegov.R6` | Errors (C-ERR-2): a connection or DNS failure raises `network`; a timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from the `Retry-After` header; 404 raises `not_found`; 400, 5xx, 3xx (C-NET-6) or a body outside the R3 shape raises `upstream`. | listActionPlans | C-ERR-2, C-NET-6 | convention | n/a |
| `transferegov.R7` | GET retries at most 2 times on `network`, `timeout`, 502, 503 and 504, waiting 1 s then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://api.transferegov.gestao.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). An unknown option or bad value raises `invalid_argument` before any request. | listActionPlans | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `transferegov.R8` | Check order (C-SIG-12): options first, then `query` and its unknown keys, then fields in order `year`, `beneficiaryCnpj`, `page`. The first failure decides the error. | listActionPlans | C-SIG-12, C-OPT-1 | convention | n/a |

## Edge cases

- Masked CNPJ input (`11.222.333/0001-81`) is normalized before querying because PostgREST matches only the unmasked value (live check 2026-12-30).
- Alphanumeric CNPJ shape (`12.abc.345/01de-35`) is accepted after uppercasing and stripping separators (DEC-668).
- A response with 101 rows sets `hasMore: true` and returns the first 100 items (R4).
- All 7 bank, branch and account columns are excluded from `select` and from `ActionPlan` (DEC-665).
- `policyAreas`, `budgetDescription` and `impedimentReason` may be `null`; every other field is required and non-null (live check 2026-12-30).

## Examples

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `{}` | listActionPlans | `{ items: [2 rows], hasMore: false }` | R2, R3, R4 | derived | fixture `planos-acao-pagina` |
| `{"year": 2024, "beneficiaryCnpj": " 11.222.333/0001-81 ", "page": 1}` | listActionPlans | `{ items: [1 row], hasMore: false }` | R1, R2, R3 | derived | fixture `planos-acao-filtrado` |
| `{"beneficiaryCnpj": "12.abc.345/01de-35"}` | listActionPlans | `{ items: [1 row], hasMore: false }` | R1, R2, R3 | derived | fixture `planos-acao-alfa` |
| `{"year": 2099}` | listActionPlans | `{ items: [], hasMore: false }` | R5 | derived | fixture `planos-acao-vazio` |
| `{"year": 2024}` | listActionPlans | `{ items: [100 rows], hasMore: true }` | R4 | derived | fixture `planos-acao-mais-de-100` |
| `{"year": 2024, "page": 2}` | listActionPlans | `{ items: [1 row], hasMore: false }` | R2, R4 | derived | fixture `planos-acao-pagina-2` |
| `null` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"unknown": 1}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"year": 2019}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"beneficiaryCnpj": "123"}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"page": 0}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |

## Open points

1. Live API data range checked on 2026-12-30 covers `ano_plano_acao` from 2020 to 2026 (`id_plano_acao` 3192 to 98172).
2. All conformance fixtures in `spec/domains/transferegov/fixtures/` and `tools/replay/cases/transferegov.json` use synthetic data.
