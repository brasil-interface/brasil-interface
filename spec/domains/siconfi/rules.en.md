# SICONFI (`siconfi`)

> Catalog (generated, do not edit): family `apis` · `siconfi.listEntities` (consensus, unconfirmed), `siconfi.getRreo` (consensus, unconfirmed), `siconfi.getRgf` (consensus, unconfirmed), `siconfi.getDca` (consensus, unconfirmed)

## What it is

SICONFI (National Treasury) publishes federative entities and fiscal reports (RREO, RGF and DCA) via a public keyless ORDS API (DEC-520 to DEC-523). Endpoint discovery used `github.com/Mcp-Brasil/mcp-brasil` (MIT) as a reference only, with no code copied.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `siconfi-api-swagger` | SICONFI API Swagger 2.0 specification (siconfi.yaml) | 1 | https://apidatalake.tesouro.gov.br/docs/siconfi.yaml | read | Saved in `spec/evidence/siconfi-api-swagger.yaml` on 2026-12-29. |
| `siconfi-api-live` | SICONFI ORDS live API responses | 1 | https://apidatalake.tesouro.gov.br/ords/siconfi/tt/ | read | Verified live 2026-12-29 for `/entes`, `/rreo`, `/rgf`, and `/dca`. |
| `mcp-brasil-siconfi` | Mcp-Brasil/mcp-brasil (MIT) | 2 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Endpoint discovery reference only; no code copied. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `siconfi.listEntities` | network (`apis`) | `() -> list<SiconfiEntity>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `siconfi.getRreo` | network (`apis`) | `(query: record<RreoQuery>) -> list<RreoEntry>`, with `RreoQuery = { year: int, period: int, entityCode: int, statementType: optional<enum<standard,simplified>>, annex: optional<string> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `siconfi.getRgf` | network (`apis`) | `(query: record<RgfQuery>) -> list<RgfEntry>`, with `RgfQuery = { year: int, period: int, entityCode: int, power: string, periodicity: optional<enum<quadrimestral,semestral>>, statementType: optional<enum<standard,simplified>>, annex: optional<string> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `siconfi.getDca` | network (`apis`) | `(query: record<DcaQuery>) -> list<DcaEntry>`, with `DcaQuery = { year: int, entityCode: int, annex: optional<string> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `siconfi.R1` | The clients call the public SICONFI ORDS API at `{baseUrl}/ords/siconfi/tt` (default `https://apidatalake.tesouro.gov.br`), with no key. Endpoint discovery used `github.com/Mcp-Brasil/mcp-brasil` (MIT) as a reference only, with no code copied; URLs, parameters and fields were verified against the official specification and live API (DEC-520). | listEntities, getRreo, getRgf, getDca | `siconfi-api-swagger` (info, paths); `mcp-brasil-siconfi` (discovery only) | official | read |
| `siconfi.R2` | Every success reply is an ORDS JSON object with an `items` list and a boolean `hasMore`. While `hasMore` is `true`, the client sends another GET to the same URL on `{baseUrl}` with `offset` equal to the total number of items read so far, ignoring `links[].href` (which exposes an internal Oracle VCN hostname). `hasMore: true` with an empty `items` list, or more than 20 pages, raises `upstream` (DEC-521). | listEntities, getRreo, getRgf, getDca | `siconfi-api-swagger` (info); live `/dca?an_exercicio=2023&id_ente=1` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R3` | `listEntities` makes a GET to `{baseUrl}/ords/siconfi/tt/entes`. Each item becomes `SiconfiEntity`: `ibgeCode` (`cod_ibge`, count), `name` (`ente`), `isCapital` (`capital` trimmed: `"1"` gives `true`, `"0"` gives `false`, anything else raises `upstream`), `region` (`regiao`), `uf` (`uf`, text or none; `null` for União), `sphere` (`esfera`), `year` (`exercicio`, count), `population` (`populacao`, count) and `cnpj` (`cnpj`). These names and types follow the live API where it diverges from the Swagger spec (DEC-522). | listEntities | `siconfi-api-swagger` (/entes); live `/entes` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R4` | `getRreo(query, options?)` takes `RreoQuery` (`year`, `period`, `entityCode`, optional `statementType`, optional `annex`) and makes a GET to `{baseUrl}/ords/siconfi/tt/rreo` with `an_exercicio`, `nr_periodo`, `co_tipo_demonstrativo` (`RREO` for `statementType: standard`, default; `RREO Simplificado` for `simplified`) and `id_ente`, plus `no_anexo` when `annex` is provided. `year` is an integer from 1 to 9999; `period` from 1 to 6; `entityCode` from 1 to 9999999. Each item becomes `RreoEntry` including `esfera` and `valor` as a signed `decimal` (DEC-522, DEC-523). | getRreo | `siconfi-api-swagger` (/rreo); live `/rreo` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R5` | `getRgf(query, options?)` takes `RgfQuery` (`year`, `period`, `entityCode`, `power`, optional `periodicity`, optional `statementType`, optional `annex`) and makes a GET to `{baseUrl}/ords/siconfi/tt/rgf` with `an_exercicio`, `in_periodicidade` (`Q` for `periodicity: quadrimestral`, default; `S` for `semestral`), `nr_periodo`, `co_tipo_demonstrativo` (`RGF` for `statementType: standard`, default; `RGF Simplificado` for `simplified`), `co_poder` and `id_ente`, plus `no_anexo` when `annex` is provided. `year` is an integer from 1 to 9999; `period` from 1 to 3 (or 1 to 2 when `semestral`); `entityCode` from 1 to 9999999. `power` has at most 256 code points before trimming (C-NORM-8) and is trimmed ASCII upper-case text: `E`, `L`, `J`, `M` or `D`; any other value, one that is not text or not valid text included, raises `invalid_argument` (C-NORM-1). Each item becomes `RgfEntry` including `esfera` and `valor` as a signed `decimal` (DEC-522, DEC-523). | getRgf | `siconfi-api-swagger` (/rgf); live `/rgf` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R6` | `getDca(query, options?)` takes `DcaQuery` (`year`, `entityCode`, optional `annex`) and makes a GET to `{baseUrl}/ords/siconfi/tt/dca` with `an_exercicio` and `id_ente`, plus `no_anexo` when `annex` is provided. `year` is an integer from 1 to 9999; `entityCode` from 1 to 9999999. Each item becomes `DcaEntry` with `valor` as a signed `decimal` (DEC-522, DEC-523). | getDca | `siconfi-api-swagger` (/dca); live `/dca` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R7` | When `annex` is provided, it must be text (any other type raises `invalid_argument`, field `annex`), at most 256 code points before trimming (C-NORM-8), and non-empty after trimming (C-NORM-2); otherwise `invalid_argument` (field `annex`). Query values use RFC 3986 percent-encoding (space as `%20`). | getRreo, getRgf, getDca | C-NORM-1, C-NORM-2, C-NORM-8, C-OPT-1 | convention | n/a |
| `siconfi.R8` | An empty `items` list returns an empty list (C-NULL-2). A count is a JSON integer with no exponent and no non-zero fraction, from 0 to 2^53 - 1. A `decimal` is the JSON number text (positive, negative or zero), without trailing fractional zeros or a trailing dot; an exponent or wrong type raises `upstream`. A missing field or wrong type raises `upstream`. A whole-number field that arrives as `-0` raises `upstream`. A decimal that arrives as `-0` or `-0.0` is `-0`. | listEntities, getRreo, getRgf, getDca | C-NULL-2, brasilApi.R18, bcbFocus.R3 | convention | n/a |
| `siconfi.R9` | Errors (C-ERR-2): a connection or DNS failure raises `network`; a timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from the `Retry-After` header; 404 raises `not_found`; 5xx, 400, 3xx (C-NET-6) and an invalid body raise `upstream`. GET retries at most 2 times on `network`, `timeout`, 502, 503 and 504 (1 s and 2 s waits, C-NET-3). Client options (C-NET-2): `baseUrl` (default `https://apidatalake.tesouro.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). | listEntities, getRreo, getRgf, getDca | C-ERR-2, C-NET-2, C-NET-3, C-NET-6, C-OPT-1 | convention | n/a |
| `siconfi.R10` | Check order (C-SIG-12, DEC-366): client options first, then the query record fields in declaration order (in `getRgf`, `periodicity` decides the upper bound of `period`). The first failure decides the error, before any request. | listEntities, getRreo, getRgf, getDca | C-SIG-12, C-OPT-1, DEC-366 | convention | n/a |

## Edge cases

- `/entes`: `capital` comes right-padded (`"0  "`, `"1  "`); União (`cod_ibge: 1`) has `uf: null`; states have `uf: "BR"`.
- `/dca` for União (`id_ente: 1`, 2023) paginates across 2 pages (`hasMore: true`, 5,849 rows). `links[].href` points to an internal host and is ignored.
- Monetary `valor` can be negative, zero, integer or fractional.

## Examples

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `[]` | listEntities | `4` row(s) | R1, R2, R3 | derived | fixture `entes-recorte` |
| `[]` | listEntities | error `invalid_argument` | R9, R10 | convention | fixture `sem-requisicao` |
| `[]` | listEntities | error `upstream` | R9 | convention | fixture `entes-500-sintetico` |
| `[{"year": 2024, "period": 1, "entityCode": 3550308}]` | getRreo | `3` row(s) | R1, R2, R4, R8 | derived | fixture `rreo-sp-2024-b1` |
| `[{"year": 2024, "period": 1, "entityCode": 3550308, "annex": "  RREO-Anexo 01 "}]` | getRreo | `1` row(s) | R4, R7 | derived | fixture `rreo-sp-2024-b1-anexo01` |
| `[{"year": 2024, "period": 1, "entityCode": 9999999}]` | getRreo | `0` row(s) | R4, R8 | derived | fixture `rreo-vazio` |
| `[{"year": 2024, "period": 7, "entityCode": 3550308}]` | getRreo | error `invalid_argument` | R4 | convention | fixture `sem-requisicao` |
| `[{"year": 0, "period": 1, "entityCode": 3550308}]` | getRreo | error `invalid_argument` | R4 | convention | fixture `sem-requisicao` |
| `[{"year": 2024, "period": 1, "entityCode": 3550308, "annex": "   "}]` | getRreo | error `invalid_argument` | R7, R10 | convention | fixture `sem-requisicao` |
| `[{"year": 2024, "period": 1, "entityCode": 3550308, "power": " e "}]` | getRgf | `2` row(s) | R1, R2, R5, R8 | derived | fixture `rgf-sp-2024-q1-e` |
| `[{"year": 2024, "period": 1, "entityCode": 4305371, "power": "E", "periodicity": "semestral", "statementType": "simplified"}]` | getRgf | `1` row(s) | R5 | derived | fixture `rgf-charrua-2024-s1-e` |
| `[{"year": 2024, "period": 3, "entityCode": 4305371, "power": "E", "periodicity": "semestral"}]` | getRgf | error `invalid_argument` | R5 | convention | fixture `sem-requisicao` |
| `[{"year": 2024, "period": 1, "entityCode": 3550308, "power": "X"}]` | getRgf | error `invalid_argument` | R5 | convention | fixture `sem-requisicao` |
| `[{"year": 2023, "entityCode": 3550308}]` | getDca | `2` row(s) | R1, R2, R6, R8 | derived | fixture `dca-sp-2023` |
| `[{"year": 2023, "entityCode": 1}]` | getDca | `2` row(s) | R2, R6 | derived | fixture `dca-paginado-sintetico` |
| `[{"year": 2023, "entityCode": 0}]` | getDca | error `invalid_argument` | R6 | convention | fixture `sem-requisicao` |

## Open points

- Only `/entes`, `/rreo`, `/rgf`, and `/dca` are in scope; MSC and `extrato_entregas` are deferred.
