# TCE-SP (`tceSp`)

> Catalog (generated, do not edit): family `apis` · `tceSp.listMunicipalities` (consensus, cited), `tceSp.listRevenues` (consensus, cited)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

The São Paulo State Court of Accounts (TCE-SP) Transparência API publishes the list of municipalities audited by the court and their monthly revenues, with no API key (DEC-680 to DEC-684). Endpoint discovery used `github.com/Mcp-Brasil/mcp-brasil` (MIT) as a reference only, with no code copied; every URL, parameter, and JSON field was verified live against `https://transparencia.tce.sp.gov.br/api` on 2026-12-30.

This domain includes municipalities and revenues only. Municipal expenses (`despesas`) are intentionally excluded because live payloads mix in `PESSOA FÍSICA` payees (private-citizen PII) and average ~2.9 MB per month (DEC-680).

**Monetary amounts:** the `amount` field (`vl_arrecadacao`) arrives in Brazilian format (for example `"3.792,38"` or `"-2.214.853,95"`, using `.` for thousands and `,` for decimals) and is preserved **verbatim as exact text**, without float conversion or separator reformatting (DEC-681).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `tce-sp-api-live` | TCE-SP Transparência API (live responses) | 1 | `https://transparencia.tce.sp.gov.br/api` | read | Verified live on 2026-12-30: `/api/json/municipios` (644 items, excluding São Paulo capital) and `/api/json/receitas/{municipio}/{ano}/{mes}`. |
| `mcp-brasil-tce-sp` | `Mcp-Brasil/mcp-brasil` (MIT) | 2 | `https://github.com/Mcp-Brasil/mcp-brasil` | cited | Endpoint discovery reference only; no code copied. |

Every fixture in `fixtures/` is synthetic and invented, containing zero private-citizen PII.

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `tceSp.listMunicipalities` | network (`apis`) | `(options?) -> list<TceSpMunicipality>`, where `TceSpMunicipality = { slug: string, name: string }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `tceSp.listRevenues` | network (`apis`) | `(query: record<RevenueQuery>, options?) -> list<Revenue>`, where `RevenueQuery = { municipality: string, year: int, month: int }` and `Revenue = { agency: string, month: string, source: string, application: string, heading: string, subheading: string, amount: string }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Normalisation

- `query.municipality`: string up to 256 code points before trimming (C-NORM-8), trimmed (C-NORM-2), ASCII lowercased, matching `^[a-z0-9]+(-[a-z0-9]+)*$`.
- `query.year`: integer from `2014` to `2100` inclusive.
- `query.month`: integer from `1` to `12` inclusive.
- Every upstream string returned by the API (including Brazilian-format `amount` such as `"3.792,38"`, empty `subheading` `""`, and upstream HTML entities such as `&quot;`) is preserved verbatim (DEC-681, DEC-684).

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `tceSp.R1` | Clients call the public TCE-SP API at `{baseUrl}/api/json` (default `https://transparencia.tce.sp.gov.br`), with no key: `listMunicipalities` calls `GET {baseUrl}/api/json/municipios` and `listRevenues` calls `GET {baseUrl}/api/json/receitas/{municipality}/{year}/{month}`. Municipal expenses are excluded because payloads mix in `PESSOA FÍSICA` payees (private-citizen PII) and average ~2.9 MB per month (DEC-680). Endpoint discovery used `github.com/Mcp-Brasil/mcp-brasil` (MIT) with no code copied. | listMunicipalities, listRevenues | `tce-sp-api-live`; `mcp-brasil-tce-sp` | consensus | cited |
| `tceSp.R2` | `query` of `listRevenues` is a `RevenueQuery` object with exactly `municipality`, `year`, and `month`. A non-object, missing/null field, or wrong field type raises `invalid_argument` (`tceSp.R2`); an unknown key raises `invalid_argument` (`C-OPT-1`). Fields are checked in declaration order (DEC-366, DEC-682): `municipality` (string up to 256 code points before trimming, trimmed and ASCII-lowercased, matching `^[a-z0-9]+(-[a-z0-9]+)*$`, preventing path injection), `year` (integer `2014..2100`), and `month` (integer `1..12`). All checks run before any HTTP request (DEC-683). | listRevenues | C-NORM-2, C-NORM-8, C-OPT-1, DEC-366, DEC-682, DEC-683 | convention | n/a |
| `tceSp.R3` | `listMunicipalities` expects a JSON array of `{municipio, municipio_extenso}` objects (both strings) and maps each to `TceSpMunicipality {slug, name}`. Results are sorted ascending by `slug` (C-NULL-2, DEC-684). | listMunicipalities | `tce-sp-api-live` (`/api/json/municipios`, 2026-12-30); C-NULL-2 | consensus | cited |
| `tceSp.R4` | `listRevenues` expects a JSON array of `{orgao, mes, ds_fonte_recurso, ds_cd_aplicacao_fixo, ds_alinea, ds_subalinea, vl_arrecadacao}` objects (all strings) and maps each to `Revenue {agency, month, source, application, heading, subheading, amount}`. Preserves server row order and keeps every string verbatim, including empty `ds_subalinea` (`""`), upstream HTML entities (`&quot;`), and **exact Brazilian-format `amount` text** (e.g. `"3.792,38"`, `"-2.214.853,95"`) without numeric conversion (DEC-681, DEC-684). | listRevenues | `tce-sp-api-live` (`/api/json/receitas/...`, 2026-12-30); DEC-681, DEC-684 | consensus | cited |
| `tceSp.R5` | An empty array `[]` returns an empty list (C-NULL-2). On the live API, municipalities outside TCE-SP jurisdiction (such as `sao-paulo`, audited by TCM-SP) or periods with no published revenues return HTTP 200 with `[]`. | listMunicipalities, listRevenues | `tce-sp-api-live` (2026-12-30); C-NULL-2 | consensus | cited |
| `tceSp.R6` | Errors (C-ERR-2): connection or DNS failure raises `network`; timeout raises `timeout`; 404 raises `not_found`; 429 raises `rate_limited` with `retryAfter` from `Retry-After` (seconds or HTTP date); 5xx, 400, 3xx (redirects are never followed, C-NET-6), and any body outside the R3/R4 shape (invalid JSON, non-array, missing field, or non-string field) raise `upstream`. | listMunicipalities, listRevenues | C-ERR-2, C-NET-6 | convention | n/a |
| `tceSp.R7` | GET retries at most 2 times, only on `network`, `timeout`, 502, 503, and 504, waiting 1 s and then 2 s (C-NET-3). | listMunicipalities, listRevenues | C-NET-3 | convention | n/a |
| `tceSp.R8` | Client options (C-NET-2, C-OPT-1): `baseUrl` (default `https://transparencia.tce.sp.gov.br`), `timeout` (default 10 s), and `userAgent` (default `brasil-interface/<version>`). Options are checked before `query` (C-SIG-12). Unknown or invalid options raise `invalid_argument` before any request. | listMunicipalities, listRevenues | C-NET-2, C-OPT-1, C-SIG-12 | convention | n/a |

## Edge cases

- São Paulo capital (`sao-paulo`) is not listed in `/api/json/municipios` (it is audited by TCM-SP); querying revenues for `sao-paulo` returns `[]` (R5).
- The live API returned HTTP 200 with `[]` for `municipio-inexistente`, months `0` and `13`, and years `2013` and `2099`; `tceSp.R2` validates those locally before calling the API.
- The live API returned HTTP 429 under burst requests; `tceSp.R6` maps that to `rate_limited` with `retryAfter`.
- In 2014 responses, `ds_subalinea` is populated; in 2024 and 2025 it is often `""`.
- `vl_arrecadacao` values may be negative (e.g. deductions such as `"-2.214.853,95"`).

## Open points

- Municipal expenses (`despesas`) remain out of scope while payloads mix in `PESSOA FÍSICA` payees.
