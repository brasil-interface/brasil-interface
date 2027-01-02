# ANEEL (`aneel`)

> Catalog (generated, do not edit): family `apis` · `aneel.listTariffFlags` (consensus, unconfirmed), `aneel.searchDatasets` (consensus, unconfirmed)

## What it is

Public electricity tariff flags and open dataset metadata from ANEEL (Agência Nacional de Energia Elétrica) via the CKAN v3 action API. Network client (`apis`), no API key, zero PII (DEC-580 to DEC-584). Endpoint discovery credited to `github.com/Mcp-Brasil/mcp-brasil` (MIT); all URLs and fields were verified live against `https://dadosabertos.aneel.gov.br/api/3/action/` on 2026-12-30.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `aneel-ckan-api` | ANEEL Dados Abertos CKAN v3 API | 1 | `https://dadosabertos.aneel.gov.br/api/3/action/` | read | Live checks on 2026-12-30 for `datastore_search` (144 tariff flags) and `package_search`. |
| `mcp-brasil-aneel` | `github.com/Mcp-Brasil/mcp-brasil` (MIT) | 3 | endpoint discovery | cited | Credited for endpoint discovery only; no code copied. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `aneel.listTariffFlags` | network (`apis`) | `(page: int, options?) -> record<TariffFlagPage>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `aneel.searchDatasets` | network (`apis`) | `(query: record<AneelDatasetSearchQuery>, options?) -> record<AneelDatasetPage>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source | Provenance | Status |
|---|---|---|---|---|---|
| `aneel.R1` | `page` is an integer from 1 to 1000000 (in dynamic languages, a bool, fraction, or non-integer also fails). Any value outside this range raises `invalid_argument` (field `page`) before any request. | listTariffFlags, searchDatasets | DEC-581 | convention | n/a |
| `aneel.R2` | `listTariffFlags` makes one GET to `{baseUrl}/api/3/action/datastore_search?resource_id=0591b8f6-fe54-437b-b72b-1aa2efd46e42&limit=50&offset={(page - 1) * 50}`. The `resource_id` is fixed to the official activated tariff flags resource (live check on 2026-12-30: 144 records). | listTariffFlags | `aneel-ckan-api`, `mcp-brasil-aneel` | consensus | unconfirmed |
| `aneel.R3` | A success reply from `datastore_search` is a JSON object with `success: true` and a `result` object containing `total` (integer >= 0, <= 2^53 - 1) and a `records` list. Each item becomes a `TariffFlag`: `id` (`_id`, integer >= 0, <= 2^53 - 1), `generatedDate` (`DatGeracaoConjuntoDados`, ISO date `YYYY-MM-DD`), `competenceDate` (`DatCompetencia`, ISO date `YYYY-MM-DD`), `flagName` (`NomBandeiraAcionada`, text) and `additionalValue` (`VlrAdicionalBandeira`, value in R$/MWh per `VlrAdicionalBandeiraRSMWh` in ANEEL's sister `Bandeira Tarifária - Adicional` resource, raw text with Brazilian decimal comma unchanged, including `",00"` for Verde). Rows are not sorted by month; server order is preserved and `hasMore` is `offset + len(records) < total` using the requested `offset` (`(page - 1) * 50`). A missing field, `success` other than `true`, or wrong type raises `upstream`. An integer is read from the text of the JSON number, so `144.0` gives 144; a fraction (`144.5`), an exponent, a negative number or one above the bound raises `upstream` (DEC-585). A whole-number field that arrives as `-0` raises `upstream`. | listTariffFlags | `aneel-ckan-api`, DEC-583, DEC-584 | consensus | unconfirmed |
| `aneel.R4` | In `searchDatasets`, the `query` argument is an `AneelDatasetSearchQuery` record (`query` required and `page` optional, default `1`). If the argument is not an object/record, it raises `invalid_argument` (field `query`). An unknown key raises `invalid_argument` naming that key (C-OPT-1). The `query` field is a string (C-NORM-1; any other value or lone surrogate raises `invalid_input`, field `query`). More than 256 code points before trimming (C-NORM-8) raises `invalid_argument` (field `query`). It is trimmed (C-NORM-2); empty after trimming raises `invalid_argument` (field `query`). When present and non-null, `page` follows aneel.R1 (field `page`). | searchDatasets | DEC-582, C-NORM-1/2/8 | convention | n/a |
| `aneel.R5` | `searchDatasets` makes one GET to `{baseUrl}/api/3/action/package_search?q={text}&rows=20&start={(page - 1) * 20}`. `{text}` is the trimmed `query`, percent-encoded per RFC 3986 (ASCII letters, ASCII digits and `-._~` stay; other UTF-8 bytes become uppercase `%XX`; space becomes `%20`). | searchDatasets | `aneel-ckan-api`, `mcp-brasil-aneel` | consensus | unconfirmed |
| `aneel.R6` | A success reply from `package_search` is a JSON object with `success: true` and a `result` object containing `count` (integer >= 0, <= 2^53 - 1) and a `results` list. Each item becomes an `AneelDatasetSummary`: `id` (text), `name` (text), `title` (text), `notes` (text or none), `organization` (`organization.title` when `organization` is an object with string `title`, or none when `organization` is `null` or `title` is `null`; missing key raises `upstream`), `resourceCount` (`num_resources`, integer >= 0, <= 2^53 - 1), `modifiedAt` (`metadata_modified`, text or none) and `licenseTitle` (`license_title`, text or none; empty string is kept). Server order is preserved and `hasMore` is `start + len(results) < count` using the requested `start` (`(page - 1) * 20`). A missing key, `success` other than `true`, or wrong type raises `upstream`. An integer is read from the text of the JSON number, so `144.0` gives 144; a fraction (`144.5`), an exponent, a negative number or one above the bound raises `upstream` (DEC-585). A whole-number field that arrives as `-0` raises `upstream`. | searchDatasets | `aneel-ckan-api`, DEC-584 | consensus | unconfirmed |
| `aneel.R7` | Errors (C-ERR-2): a connection or DNS failure raises `network`; a timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from the `Retry-After` header; 404 raises `not_found`; 5xx, 409 (CKAN Validation Error), any other status outside 2xx (3xx included, C-NET-6), and a body outside R3/R6 shape raise `upstream`. | both | C-ERR-2, C-NET-6, DEC-584 | convention | n/a |
| `aneel.R8` | GET retries at most 2 times, only on `network`, `timeout`, 502, 503 and 504, waiting 1 s and then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://dadosabertos.aneel.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). An unknown option or bad value raises `invalid_argument` (field: option name) before any request. | both | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `aneel.R9` | Check order (C-SIG-12): options first; in `listTariffFlags`, then `page`; in `searchDatasets`, then the `query` object (shape and unknown keys), then `query.query`, and finally `query.page`. The first failure decides the error. | both | C-SIG-12 | convention | n/a |

## Edge cases

- Unit of `additionalValue` (`VlrAdicionalBandeira`): **R$/MWh** (divide by 10 for R$/100 kWh). The `Acionamento` dictionary (`dm-bandeira-tarifaria-acionamento.pdf`, v1.0, 2023-03-01, https://dadosabertos.aneel.gov.br/dataset/7f43a020-6dc5-44b8-80b4-d97eaa94436c/resource/f6babd6e-c21f-4854-8288-d83ba4a08f1d/download/dm-bandeira-tarifaria-acionamento.pdf) describes `VlrAdicionalBandeira` without a unit; the sister resource `Bandeira Tarifária - Adicional` (`5879ca80-b3bd-45b1-a135-d9b77c1d5b36`, dictionary `dm-bandeira-tarifaria-adicional.pdf`, https://dadosabertos.aneel.gov.br/dataset/7f43a020-6dc5-44b8-80b4-d97eaa94436c/resource/1769e263-eb42-4f2e-b68f-e20c2250e6e5/download/dm-bandeira-tarifaria-adicional.pdf) names the matching column `VlrAdicionalBandeiraRSMWh` with identical values (`REH nº 3.306/2024`: `18,85`, `44,63`, `78,77`; `RES CREG nº 3/2021`: `142,00`). That PDF's prose mistakenly writes "quilowatt-hora kWh" instead of MWh (DEC-583).
- `VlrAdicionalBandeira` keeps the Brazilian decimal comma, and for Bandeira Verde is `",00"` with no leading zero (live-verified across all 144 records on 2026-12-30); kept verbatim (DEC-583).
- `datastore_search` does not return records sorted by month (`DatCompetencia`); server order is preserved (DEC-581).
- `license_title` can be `""` (empty string) in live responses (3 of 50 datasets checked); empty string is preserved as a present string, while `null` maps to `none`.
- All fixtures use synthetic, zero-PII records.
