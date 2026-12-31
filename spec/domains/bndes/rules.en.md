# BNDES Open Data (`bndes`)

> Catalog (generated, do not edit): family `apis` · `bndes.searchDatasets` (consensus, unconfirmed), `bndes.getDataset` (consensus, unconfirmed)

## What it is

BNDES publishes its open data catalog through a CKAN v3 API at `https://dadosabertos.bndes.gov.br/api/3/action/`. `searchDatasets` searches datasets with fixed page size 20, and `getDataset` fetches one dataset's metadata and resources by slug or UUID. Both search the CKAN catalog and return dataset descriptions and file links; they do not return loans or financing operations. They are network clients (`apis`), no key (DEC-570, DEC-571, DEC-572, DEC-573).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `bndes-ckan-api` | BNDES Dados Abertos CKAN v3 API | 1 | https://dadosabertos.bndes.gov.br/api/3/action/ | read | Verified live on 2026-12-30 (`package_search` returned 47 datasets and 688 resources; `package_show` accepts slug or UUID and returns HTTP 404 JSON on unknown id). |
| `mcp-brasil` | Mcp-Brasil/mcp-brasil (MIT) | 3 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Endpoint discovery only. No code copied; every URL and field verified live. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `bndes.searchDatasets` | network (`apis`) | `(query: record<BndesDatasetSearchQuery>, options?) -> record<BndesDatasetPage>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `bndes.getDataset` | network (`apis`) | `(name: string, options?) -> optional<record<BndesDataset>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `bndes.R1` | `searchDatasets` takes a `BndesDatasetSearchQuery` record (`query` and optional `page`). If it is not an object, it raises `invalid_argument` (field `query`). An unknown key raises `invalid_argument` (field: that key, C-OPT-1). `query` must be valid text (C-NORM-1), at most 256 code points before trimming (C-NORM-8, DEC-345), trimmed (C-NORM-2) and non-empty; any violation raises `invalid_argument` (field `query`). Absent or `null` `page` defaults to `1`; when given, it must be a whole number (not boolean or fractional) from `1` to `450359962737049` (so `(page - 1) * 20 <= 2^53 - 1`), else `invalid_argument` (field `page`). | searchDatasets | C-NORM-1, C-NORM-2, C-NORM-8, C-OPT-1, DEC-571 | convention | n/a |
| `bndes.R2` | `name` in `getDataset` is a string (C-NORM-1; any other value, or text with a lone surrogate, raises `invalid_input`, field `name`). More than 256 code points before trimming (C-NORM-8, DEC-345) raises `invalid_argument` (field `name`). Trimmed (C-NORM-2); empty after that raises `invalid_argument` (field `name`). | getDataset | C-NORM-1, C-NORM-2, C-NORM-8, DEC-345 | convention | n/a |
| `bndes.R3` | `searchDatasets` makes one GET to `{baseUrl}/api/3/action/package_search?q={text}&rows=20&start={(page-1)*20}`. `getDataset` makes one GET to `{baseUrl}/api/3/action/package_show?id={name}`. Both `q` and `id` are percent-encoded as RFC 3986 query values: ASCII letters, ASCII digits and `-._~` stay; every other UTF-8 byte becomes uppercase `%XX`. | searchDatasets, getDataset | `bndes-ckan-api`; `mcp-brasil` | consensus | unconfirmed |
| `bndes.R4` | A success reply from `package_search` is a JSON object with `success: true` and a `result` object holding `count` (whole number 0 to 2^53 - 1) and a `results` list. Each item becomes `BndesDatasetSummary`: `id`, `name`, `title` (required strings), `notes` (string or none), `link` (`url`, string or none; empty string becomes none), `organization` (`organization.title` when `organization` is an object with string `title`, else none when `organization` is null), `modifiedAt` (`metadata_modified`, string or none) and `resourceCount` (`num_resources`, whole number 0 to 2^53 - 1). `hasMore` is `start + len(results) < count`. A whole-number field that arrives as `-0` raises `upstream`. | searchDatasets | `bndes-ckan-api` (live 2026-12-30) | consensus | unconfirmed |
| `bndes.R5` | In `getDataset`, HTTP 404 returns `none` (C-NULL-1). A success reply is a JSON object with `success: true` and a `result` object that becomes `BndesDataset`: `id`, `name`, `title`, `notes`, `link` (`url`, empty string becomes none), `organization` (`organization.title` or none), `licenseTitle` (`license_title`, string or none), `modifiedAt` (`metadata_modified`, string or none), `tags` (list of each element's string `name` from `tags`) and `resources` (list of `BndesDatasetResource`). Each resource has `id`, `name`, `format` (required strings), `resourceLink` (`url`, string or none; empty string becomes none), `description` (string or none), `size` (whole number 0 to 2^53 - 1 or none) and `lastModified` (`last_modified`, string or none). Live check on 2026-12-30 (688 resources): 1 resource had `url: ""`, `size: null` and `last_modified: null`; largest `size` seen was `1213482601`. A whole-number field that arrives as `-0` raises `upstream`. | getDataset | `bndes-ckan-api` (live 2026-12-30), DEC-572 | consensus | unconfirmed |
| `bndes.R6` | Errors (C-ERR-2): a connection or DNS failure raises `network`; a timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from the `Retry-After` header; 404 raises `not_found` in `searchDatasets` and returns `none` in `getDataset`; 3xx (C-NET-6), 400, 5xx, `success != true`, a missing required field or a body outside the R4/R5 shape raises `upstream`. | searchDatasets, getDataset | C-ERR-2, C-NET-6 | convention | n/a |
| `bndes.R7` | GET retries at most 2 times, only on `network`, `timeout`, 502, 503 and 504, waiting 1 s and then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://dadosabertos.bndes.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). An unknown option or a bad value raises `invalid_argument` (field: the option name) before any request. | searchDatasets, getDataset | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `bndes.R8` | Check order (C-SIG-12): options first, then the argument (`query` or `name`). Inside `BndesDatasetSearchQuery`, `query` is checked before `page`. The first failure decides the error. | searchDatasets, getDataset | C-SIG-12, C-OPT-1 | convention | n/a |

## Edge cases

- Live check on 2026-12-30 found 1 of 688 resources with `url: ""`, `size: null` and `last_modified: null`; `link` and `resourceLink` map `""` to `none`.
- `package_show` accepts both slug `name` and UUID `id`, and returns HTTP 404 JSON with `success: false` when not found.
- `package_search` returns HTTP 200 with `count: 0, results: []` when nothing matches (even for syntax like `[`).
- `page = 450359962737050` fails before any request because `(page - 1) * 20` exceeds `2^53 - 1`.

## Examples

See `spec/domains/bndes/contract.json` for all synthetic fixtures and conformance cases.

## Open points

1. All fixtures use synthetic catalog data so no third-party metadata or PII enters the repository.
