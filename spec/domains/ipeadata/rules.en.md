# IPEADATA (`ipeadata`)

> Catalog (generated, do not edit): family `apis` · `ipeadata.getMetadata` (consensus, unconfirmed), `ipeadata.getValues` (consensus, unconfirmed)

## What it is

IPEADATA publishes public Brazilian macroeconomic, regional and social time series through an OData v4 service with no API key and no personal data. `getMetadata` reads a series' metadata record and `getValues` reads all observations for a series code (DEC-530). Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); every URL, entity type and field was verified directly against `https://www.ipeadata.gov.br/api/odata4` on 2026-12-29.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `ipeadata-odata4-metadata` | IPEADATA OData v4 service metadata ($metadata) | 1 | https://www.ipeadata.gov.br/api/odata4/$metadata | read | Gives entity types Metadados and Valor and function imports Metadados(SERCODIGO) and ValoresSerie(SERCODIGO). Fetched 2026-12-29. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `ipeadata.getMetadata` | network (`apis`) | `(seriesCode: string, options?) -> optional<record<SeriesMetadata>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `ipeadata.getValues` | network (`apis`) | `(seriesCode: string, options?) -> list<SeriesValue>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `ipeadata.R1` | `seriesCode` is a string (C-NORM-1; any other value, or text with a lone surrogate, raises `invalid_input`, field `seriesCode`). More than 256 code points, counted on the text as given before its ends are trimmed (C-NORM-8), raises `invalid_argument` (field `seriesCode`). It is trimmed (C-NORM-2). Empty after that raises `invalid_argument` (field `seriesCode`). Case is kept as given (C-NORM-5 does not apply); the service matches case-insensitively (live check on 2026-12-29: `precos12_ipca12` returned `PRECOS12_IPCA12`). | getMetadata, getValues | C-NORM-1, C-NORM-2, C-NORM-8, C-ERR-2; live check 2026-12-29 | convention | n/a |
| `ipeadata.R2` | `getMetadata` makes one GET to `{baseUrl}/api/odata4/Metadados('<value>')` and `getValues` makes one GET to `{baseUrl}/api/odata4/ValoresSerie(SERCODIGO='<value>')`. `<value>` is the series code with every single quote doubled (OData string literal), then UTF-8 percent-encoded (RFC 3986): ASCII letters, ASCII digits and `-._~` stay; any other byte becomes uppercase `%XX` (a quote becomes `%27`). Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); URLs and fields were verified directly against the official API on 2026-12-29. | getMetadata, getValues | `ipeadata-odata4-metadata` (FunctionImport Metadados, ValoresSerie); live checks 2026-12-29 | convention | unconfirmed |
| `ipeadata.R3` | A success reply for `getMetadata` is a JSON object with a `value` list. An empty list returns none (C-NULL-1). More than one item raises `upstream`. The single item becomes `SeriesMetadata`: `code` (`SERCODIGO`, required text), `name` (`SERNOME`, text or none), `comment` (`SERCOMENTARIO`, text or none), `updatedAt` (`SERATUALIZACAO`, ISO text or none), `base` (`BASNOME`, text or none), `sourceAcronym` (`FNTSIGLA`, text or none), `sourceName` (`FNTNOME`, text or none), `sourceUrl` (`FNTURL`, text or none), `frequency` (`PERNOME`, text or none), `unit` (`UNINOME`, text or none), `multiplier` (`MULNOME`, text or none), `status` (`SERSTATUS`, text or none), `themeCode` (`TEMCODIGO`, required Edm.Int32 integer from -2147483648 to 2147483647, written without an exponent and with optional trailing zero fraction), `countryCode` (`PAICODIGO`, text or none) and `numeric` (`SERNUMERICA`, boolean or none). A missing key or wrong type raises `upstream`; missing is not `null`. `TEMCODIGO` that arrives as `-0` or `-0.0` raises `upstream`. Live check on 2026-12-29: `PRECOS12_IPCA12` has `MULNOME: null`; `ABATECAPRINOS` has `MULNOME: null`, `SERSTATUS: null` and `PAICODIGO: null`. | getMetadata | `ipeadata-odata4-metadata` (EntityType Metadados); fixtures `meta-ipca`, `meta-abatecaprinos` | consensus | unconfirmed |
| `ipeadata.R4` | A success reply for `getValues` is a JSON object with a `value` list, kept in service order (no paging). Each item becomes `SeriesValue`: `code` (`SERCODIGO`, required text), `date` (`VALDATA`, ISO string starting with a valid calendar date `YYYY-MM-DD` either alone or followed by `T`, returned as `YYYY-MM-DD`), `value` (`VALVALOR`, JSON number or `null` -> none) as `decimal` in plain decimal notation without redundant leading/trailing zeros or trailing dot (`e`/`E` exponents with `|exp| <= 324` are expanded exactly because `Edm.Double` emits values like `7.6183E-09` -> `0.0000000076183`; `-0` becomes `0`; `|exp| > 324` raises `upstream`; DEC-530), `territoryLevel` (`NIVNOME`, required text; `""` for macroeconomic series) and `territoryCode` (`TERCODIGO`, required text; `""` for macroeconomic series). A missing key or wrong type raises `upstream`; missing is not `null`. | getValues | `ipeadata-odata4-metadata` (EntityType Valor); fixtures `valores-ipca-recorte`, `valores-abatecaprinos-recorte` | consensus | unconfirmed |
| `ipeadata.R5` | An unknown series or one without observations returns HTTP 200 with `value: []`: `getMetadata` returns none (C-NULL-1) and `getValues` returns an empty list (C-NULL-2). Live check on 2026-12-29: `NAO_EXISTE_XYZ` and `PRECOS12''X` returned `{"value": []}` with HTTP 200 on both endpoints. | getMetadata, getValues | C-NULL-1, C-NULL-2; fixtures `meta-vazio`, `meta-aspas`, `valores-vazio`, `valores-aspas` | consensus | unconfirmed |
| `ipeadata.R6` | Errors (C-ERR-2): a connection or DNS failure raises `network`; a timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from the `Retry-After` header; 404 raises `not_found`; 5xx, 400, any other status outside 2xx including 3xx (C-NET-6) and a body outside the R3/R4 shape raise `upstream`. | getMetadata, getValues | C-ERR-2; C-NET-6; fixtures `meta-500-sintetico`, `valores-404-sintetico` | convention | n/a |
| `ipeadata.R7` | GET retries at most 2 times, only on `network`, `timeout`, 502, 503 and 504, waiting 1 s and then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://www.ipeadata.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). An unknown option or a bad value raises `invalid_argument` (field: the option name) before any request. | getMetadata, getValues | C-NET-2; C-NET-3; C-OPT-1 | convention | n/a |
| `ipeadata.R8` | Check order (C-SIG-12): options first, then `seriesCode`. The first failure decides the error. | getMetadata, getValues | C-SIG-12; C-OPT-1 | convention | n/a |

## Edge cases

- `precos12_ipca12` is sent as given and matched by the service to `PRECOS12_IPCA12` (R1).
- `PRECOS12'X` is encoded as `PRECOS12%27%27X` and returns empty (R2, R5).
- `VALVALOR` in `PRECOS12_IPCA12` starts with `7.6183E-09`, expanded to `"0.0000000076183"` (R4, DEC-530).
- Regional series such as `ABATECAPRINOS` populate `territoryLevel` (`"Estados"`) and `territoryCode` (`"26"`) and emit `.0` whole numbers (`64360.0` -> `"64360"`).
- `SERSTATUS` and `PAICODIGO` can be `null` (observed on `ABATECAPRINOS`); `MULNOME` is `null` on `PRECOS12_IPCA12`.

## Examples

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `"PRECOS12_IPCA12"` | getMetadata | `SeriesMetadata` for IPCA (`themeCode: 9`, `multiplier: null`, `numeric: true`) | R2, R3 | derived | fixture `meta-ipca` |
| `"NAO_EXISTE_XYZ"` | getMetadata | `null` | R3, R5 | derived | fixture `meta-vazio` |
| `"PRECOS12_IPCA12"` | getValues | 3 points starting with `1979-12-01` -> `"0.0000000076183"` | R2, R4 | derived | fixture `valores-ipca-recorte` |
| `"ABATECAPRINOS"` | getValues | 3 regional points (`"Estados"`, codes `"26"`, `"15"`, `"24"`) | R2, R4 | derived | fixture `valores-abatecaprinos-recorte` |
| `"NAO_EXISTE_XYZ"` | getValues | `[]` | R4, R5 | derived | fixture `valores-vazio` |
| `""` | getMetadata | error `invalid_argument` | R1 | convention | no request |
| `"PRECOS12_IPCA12"` | getValues | error `not_found` | R6 | convention | fixture `valores-404-sintetico` |

## Open points

1. The fixtures with real observations keep the first 3 rows of each live series (recorded 2026-12-29), not full time series.
2. `getValues` returns every observation for a series with no paging or filtering arguments (DEC-530).
3. In `$metadata`, `<Function Name="ValoresSerie">` declares singular return type `Ipeadata.OData4.Models.Valor`, whereas live responses return a collection in `{"value": [...]}`.
