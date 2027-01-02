# Chamber of Deputies (`camara`)

> Catalog (generated, do not edit): family `apis` · `camara.listDeputies` (consensus, unconfirmed), `camara.getDeputy` (consensus, unconfirmed), `camara.listBills` (consensus, unconfirmed), `camara.getBill` (consensus, unconfirmed)

## What it is

Public legislative data from the Brazilian Chamber of Deputies Dados Abertos v2 API: federal deputies and legislative bills (proposições). Network client (`apis`), no key (DEC-500, DEC-501).

Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT). Every URL and response field was verified directly against `https://dadosabertos.camara.leg.br/api/v2`. No code was copied.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `camara-dados-abertos-api` | Câmara dos Deputados Dados Abertos API v2 (OpenAPI) | 1 | https://dadosabertos.camara.leg.br/api/v2/api-docs | read | Official OpenAPI spec and live responses for `/deputados`, `/deputados/{id}`, `/proposicoes` and `/proposicoes/{id}`. Verified 2026-12-30. |
| `mcp-brasil-camara` | Mcp-Brasil/mcp-brasil (MIT) endpoint discovery reference | 3 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Referenced for endpoint discovery only; all URLs and response fields verified directly against the official Câmara API v2. No code copied. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|---|
| `camara.listDeputies` | network (`apis`) | `(uf: uf, options?) -> list<DeputySummary>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `camara.getDeputy` | network (`apis`) | `(deputyId: int, options?) -> optional<record<Deputy>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `rate_limited`, `upstream` |
| `camara.listBills` | network (`apis`) | `(billType: string, year: int, page: int, options?) -> record<BillPage>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `camara.getBill` | network (`apis`) | `(billId: int, options?) -> optional<record<Bill>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `camara.R1` | In `listDeputies`, `uf` is trimmed, has two ASCII letters (case-insensitive) and is one of the 27 codes. Any other value raises `invalid_argument` (field `uf`) before any request (C-NORM-9). | listDeputies | C-NORM-9 | convention | n/a |
| `camara.R2` | In `getDeputy` and `getBill`, `deputyId` and `billId` are integers from 1 to 2^53 - 1 (9007199254740991). Any other value raises `invalid_argument` (field `deputyId` or `billId`) before any request. | getDeputy, getBill | C-ERR-2 | convention | n/a |
| `camara.R3` | In `listBills`, `billType` is a string (C-NORM-1; any other value or lone surrogate raises `invalid_input`, field `billType`). More than 256 code points before trimming raises `invalid_argument` (C-NORM-8). Trimmed (C-NORM-2) and ASCII-uppercased (C-NORM-5), it must match `^[A-Z]{1,10}$`; otherwise it raises `invalid_argument` (field `billType`). `year` is an integer from 1900 to 2199, inclusive; any other value raises `invalid_argument` (field `year`). `page` is an integer from 1 to 2^53 - 1 (9007199254740991), inclusive (default 1 in TS, Python, Ruby and Elixir); a non-integer raises `invalid_input`, and out of range raises `invalid_argument` (field `page`). | listBills | C-NORM-1, C-NORM-2, C-NORM-5, C-NORM-8 | convention | n/a |
| `camara.R4` | Endpoints (discovery reference: `github.com/Mcp-Brasil/mcp-brasil`, MIT; verified against official API v2): `listDeputies` sends GET `{baseUrl}/api/v2/deputados?siglaUf={UF}&itens=100&ordem=ASC&ordenarPor=nome`; `getDeputy` sends GET `{baseUrl}/api/v2/deputados/{deputyId}`; `listBills` sends GET `{baseUrl}/api/v2/proposicoes?siglaTipo={BILLTYPE}&ano={year}&pagina={page}&itens=100&ordem=ASC&ordenarPor=id`; `getBill` sends GET `{baseUrl}/api/v2/proposicoes/{billId}` (DEC-500). | listDeputies, getDeputy, listBills, getBill | `camara-dados-abertos-api` (OpenAPI paths); `mcp-brasil-camara` (discovery) | consensus | unconfirmed |
| `camara.R5` | `listDeputies` reads `dados` (list) and maps each item to `DeputySummary`: `id` (`id`, integer >= 1), `name` (`nome`), `party` (`siglaPartido`), `uf` (`siglaUf`), `legislature` (`idLegislatura`, integer >= 0), `photo` (`urlFoto`, text or none) and `email` (`email`, text or none). Keeps service order. Empty list gives `[]` (C-NULL-2). Missing key or wrong type raises `upstream`. An integer is read from the text of the JSON number, so `144.0` gives 144; a fraction (`144.5`), an exponent, a negative number, `-0` or one above 2^53 - 1 raises `upstream` (DEC-585). | listDeputies | `camara-dados-abertos-api` (schema Deputado); fixture `deputies-rr` | consensus | unconfirmed |
| `camara.R6` | `getDeputy` reads `dados` (object) and maps to `Deputy`: `id`, `name` (`ultimoStatus.nome`), `civilName` (`nomeCivil`), `party` (`ultimoStatus.siglaPartido`), `uf` (`ultimoStatus.siglaUf`), `legislature` (`ultimoStatus.idLegislatura`), `status` (`ultimoStatus.situacao`, optional), `email` (`ultimoStatus.email`, or `ultimoStatus.gabinete.email` when `ultimoStatus.email` is `null` and `gabinete` is an object; optional; when `ultimoStatus.email` is a text, `gabinete` must still be an object or `null`, and its `email` is not read), `photo` (`ultimoStatus.urlFoto`, optional), `education` (`escolaridade`, optional), `birthUf` (`ufNascimento`, optional), `birthCity` (`municipioNascimento`, optional) and `website` (`urlWebsite`, optional). `cpf` and `dataNascimento` are omitted (DEC-501). Missing key or wrong type raises `upstream`. An integer is read from the text of the JSON number, so `144.0` gives 144; a fraction (`144.5`), an exponent, a negative number, `-0` or one above 2^53 - 1 raises `upstream` (DEC-585). | getDeputy | `camara-dados-abertos-api` (schemas DeputadoID, DeputadoUltimoStatus); fixtures `deputy-220538`, `deputy-204554` | consensus | unconfirmed |
| `camara.R7` | `listBills` returns `BillPage`: `items` (from `dados`, list of `BillSummary`, keeping service order; empty list gives `[]`, C-NULL-2) and `hasMore` (`true` if `links` contains an object with `rel == "next"`, else `false`; does not auto-fetch subsequent pages). `BillSummary` has `id` (>= 1), `billType` (`siglaTipo`), `typeCode` (`codTipo`, >= 0), `number` (`numero`, >= 0), `year` (`ano`, >= 0), `summary` (`ementa`) and `presentedAt` (`dataApresentacao`, optional). `getBill` reads `dados` (object) and maps the same fields plus `typeDescription` (`descricaoTipo`, optional), `detailedSummary` (`ementaDetalhada`, optional), `keywords` (`keywords`, optional), `status` (`statusProposicao.descricaoSituacao` if `statusProposicao` is an object, else none), `statusBody` (`statusProposicao.siglaOrgao` if `statusProposicao` is an object, else none) and `fullText` (`urlInteiroTeor`, optional). Missing key or wrong type (including `links` or `rel`) raises `upstream`. An integer is read from the text of the JSON number, so `144.0` gives 144; a fraction (`144.5`), an exponent, a negative number, `-0` or one above 2^53 - 1 raises `upstream` (DEC-585). | listBills, getBill | `camara-dados-abertos-api` (schema ProposicaoRetornoPrincipal and live `/proposicoes/{id}`); fixtures `bills-pec-2023`, `bills-pl-2024-p1`, `bills-pl-2024-p999`, `bill-2196833` | consensus | unconfirmed |
| `camara.R8` | No result and errors (C-ERR-2): `getDeputy` and `getBill` return none on 404 (C-NULL-1). `listDeputies` and `listBills` raise `not_found` on 404. Connection or DNS failure raises `network`; timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from `Retry-After`; 400, 5xx, 3xx (never followed, C-NET-6), any other status outside 2xx and malformed bodies raise `upstream`. | listDeputies, getDeputy, listBills, getBill | C-ERR-2, C-NULL-1, C-NET-6 | convention | n/a |
| `camara.R9` | GET retries at most 2 times on `network`, `timeout`, 502, 503 and 504, waiting 1 s then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://dadosabertos.camara.leg.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). Unknown option or bad value raises `invalid_argument` before any request. | listDeputies, getDeputy, listBills, getBill | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `camara.R10` | Check order (C-SIG-12): options first, then parameters in signature order (`billType`, `year`, then `page` in `listBills`). The first failure decides the error. | listDeputies, getDeputy, listBills, getBill | C-SIG-12, C-OPT-1 | convention | n/a |

## Edge cases

- Active deputies return `ultimoStatus.email: null` on `/deputados/{id}` while placing their official institutional email under `ultimoStatus.gabinete.email` (DEC-501).
- `cpf` and `dataNascimento` are deliberately omitted from `Deputy` and stripped from the recorded fixtures (DEC-501).
- Former deputies (e.g. `204554`) have `email: null` in both `ultimoStatus` and `gabinete`.
- `listDeputies` requests `itens=100` without `idLegislatura`/`dataInicio`: per the OpenAPI spec, that returns only sitting deputies (SP has 70, `x-total-count: 70`, no `next` link).
- `listBills` pages with `pagina={page}&itens=100` (e.g. `PL` 2024 has `x-total-count: 4465`, 45 pages, `hasMore: true` on page 1). A page past the end (`pagina=999`) returns HTTP 200 with `dados: []` and only a `self` link (`items: [], hasMore: false`).

## Open points

1. Optional filters (`legislature`, `name`, `number`, `limit`) were deferred (DEC-500) so all 10 languages stay on `ClientOptions` without changing shared codegen.
2. Recorded `deputy-*.json` fixtures strip `cpf` and `dataNascimento` before committing.
3. Generic input-record support with `int`/`optional<int>` fields in `tools/codegen/` is out of scope for this PR; `listBills` uses 3 positional params (`billType`, `year`, `page`) with default `1` in TS, Python, Ruby and Elixir (DEC-500).
