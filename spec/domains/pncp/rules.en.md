# PNCP (`pncp`)

> Catalog (generated, do not edit): family `apis` · `pncp.listTenders` (consensus, unconfirmed), `pncp.getOrgan` (consensus, unconfirmed)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

The Portal Nacional de Contratações Públicas (PNCP) publishes public procurement notices and government organs through a public keyless API (DEC-550). This domain exposes only tender notices by publication date and organ lookup by CNPJ: contracts, awards, suppliers, and individual-supplier CPF fields are deliberately excluded (DEC-551). Endpoint discovery used `github.com/Mcp-Brasil/mcp-brasil` (MIT) as a reference only, with no code copied.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `pncp-consulta-openapi` | PNCP Consulta API OpenAPI 3.0 specification | 1 | https://pncp.gov.br/api/consulta/v3/api-docs | read | Saved in `spec/evidence/pncp-consulta-openapi.json` on 2026-12-30. |
| `pncp-pncp-openapi` | PNCP Core API OpenAPI 3.0 specification | 1 | https://pncp.gov.br/api/pncp/v3/api-docs | read | Saved in `spec/evidence/pncp-pncp-openapi.json` on 2026-12-30. |
| `pncp-api-live` | PNCP live API responses | 1 | https://pncp.gov.br/api/ | read | Verified live 2026-12-30; synthetic/anonymized slices are stored in `spec/domains/pncp/fixtures/`. |
| `mcp-brasil-pncp` | Mcp-Brasil/mcp-brasil (MIT) | 2 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Endpoint discovery reference only; no code copied. |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `pncp.listTenders` | network (`apis`) | `(query: record<TenderQuery>) -> record<TenderPage>`, with `TenderQuery = { startDate: date, endDate: date, modality: int, page: optional<int> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `pncp.getOrgan` | network (`apis`) | `(cnpj: string) -> optional<record<Organ>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `rate_limited`, `upstream` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `pncp.R1` | Clients call the public PNCP API at `{baseUrl}` (default `https://pncp.gov.br`), with no key. Endpoint discovery used `github.com/Mcp-Brasil/mcp-brasil` (MIT) as a reference only, with no code copied; URLs, parameters and fields were verified against the official OpenAPI specs and live API (DEC-550). Contracts, awards, suppliers, CPFs, `usuarioNome`, and raw source/process URLs are excluded (DEC-551). | listTenders, getOrgan | `pncp-consulta-openapi`, `pncp-pncp-openapi`, `mcp-brasil-pncp` | official | read |
| `pncp.R2` | `query` in `listTenders` is an object with only `startDate`, `endDate`, `modality` and optional `page`; a non-object or unknown key raises `invalid_argument`. Missing or wrong-typed fields (`startDate`/`endDate` not text, `modality` not an integer or boolean, present non-null `page` not an integer or boolean) raise `invalid_argument` naming the field. `startDate` and `endDate` are ISO dates (`YYYY-MM-DD`, C-SIG-10); a text that is not a real date raises `invalid_input` (field `startDate` or `endDate`). `startDate > endDate` raises `invalid_argument` (field `endDate`). `modality` must be an integer in `[1, 9999]`, else `invalid_argument` (field `modality`). Missing or null `page` defaults to `1`; it must be an integer in `[1, 2^53 - 1]`, else `invalid_argument` (field `page`) (DEC-552). | listTenders | `pncp-consulta-openapi`, `pncp-api-live` | consensus | unconfirmed |
| `pncp.R3` | `listTenders` sends GET `{baseUrl}/api/consulta/v1/contratacoes/publicacao` with query `dataInicial={YYYYMMDD}&dataFinal={YYYYMMDD}&codigoModalidadeContratacao={modality}&pagina={page}&tamanhoPagina=10`. Page size 10 is the minimum accepted by the live API (`5` returns HTTP 400) (DEC-552). | listTenders | `pncp-consulta-openapi` (`/v1/contratacoes/publicacao`), `pncp-api-live` | official | read |
| `pncp.R4` | For `listTenders`, HTTP 204 (empty body) returns `TenderPage { items: [], hasMore: false }` (DEC-553). HTTP 200 requires a JSON object with `data` (list of tenders; empty list gives `items: []`). `hasMore` is `paginasRestantes > 0` when `paginasRestantes` is present (integer >= 0, not bool); when absent or `null`, `numeroPagina < totalPaginas` (both integers >= 0, not bool); otherwise `upstream`. Each item maps to `Tender`: `controlNumber` (`numeroControlePNCP`), `purchaseNumber` (`numeroCompra`), `year` (`anoCompra`, integer >= 0), `process` (`processo`, optional text), `organCnpj` (`orgaoEntidade.cnpj`), `organName` (`orgaoEntidade.razaoSocial`), `unitName` (`unidadeOrgao.nomeUnidade`), `municipality` (`unidadeOrgao.municipioNome`), `uf` (`unidadeOrgao.ufSigla`), `modalityId` (`modalidadeId`, integer >= 0), `modalityName` (`modalidadeNome`), `status` (`situacaoCompraNome`), `description` (`objetoCompra`), `estimatedTotal` (`valorTotalEstimado`, optional decimal: JSON number text with no trailing fraction zeros or trailing dot; exponent raises `upstream`) and `publishedAt` (`dataPublicacaoPncp`). Missing required keys or wrong types raise `upstream`. Service order is kept. A whole-number field that arrives as `-0` raises `upstream`. A decimal that arrives as `-0` or `-0.0` is `-0`. | listTenders | `pncp-consulta-openapi` (`PaginaRetornoRecuperarCompraPublicacaoDTO`), `pncp-api-live` | consensus | unconfirmed |
| `pncp.R5` | `cnpj` in `getOrgan` is a string (C-NORM-1; non-string or lone surrogate raises `invalid_input`, field `cnpj`). More than 256 code points before trim raises `invalid_argument` (field `cnpj`, C-NORM-8). Trim (C-NORM-2) and remove `.`, `/`, `-` and ASCII spaces (C-NORM-3). Fold ASCII lowercase (`a`-`z`) to uppercase (`A`-`Z`, C-NORM-5, DEC-13, `cnpj.R3`). Exactly 14 characters must remain: 12 in `0`-`9`/`A`-`Z` followed by 2 digits `0`-`9` (`cnpj.R1`, DEC-554); non-ASCII characters, letters in the check-digit positions, or any other length raise `invalid_argument` (field `cnpj`) before any request. The library does not verify check digits locally (C-SIG-2); HTTP 400 from the API raises `invalid_input`. | getOrgan | C-NORM-1..C-NORM-5, C-NORM-8, C-SIG-2, `cnpj.R1`, `cnpj.R3`, `pncp-api-live` | convention | n/a |
| `pncp.R6` | `getOrgan` sends GET `{baseUrl}/api/pncp/v1/orgaos/{cnpj}`. HTTP 404 returns `none` (C-NULL-1). HTTP 400 raises `invalid_input`. HTTP 200 requires a JSON object mapped to `Organ`: `cnpj` (`cnpj`), `legalName` (`razaoSocial`), `tradeName` (`nomeFantasia`, optional text), `legalNatureCode` (`codigoNaturezaJuridica`, optional text), `legalNature` (`descricaoNaturezaJuridica`, optional text), `sphere` (`esferaId`, optional text), `power` (`poderId`, optional text), `status` (`situacaoCadastral`, optional text), `active` (`statusAtivo`, bool) and `validated` (`validado`, bool). Missing required keys or wrong types raise `upstream`. | getOrgan | `pncp-pncp-openapi` (`OrgaoConsultaDTO`), `pncp-api-live` | consensus | unconfirmed |
| `pncp.R7` | Errors (C-ERR-2): connection or DNS failure raises `network`; timeout raises `timeout`; 429 raises `rate_limited` with `retryAfter` from `Retry-After`; `getOrgan` returns `none` on 404 and raises `invalid_input` on 400; `listTenders` raises `not_found` on 404; 3xx (never followed, C-NET-6), 5xx, any other status outside 2xx and malformed bodies raise `upstream`. | listTenders, getOrgan | C-ERR-2, C-NULL-1, C-NET-6 | convention | n/a |
| `pncp.R8` | GET retries at most 2 times on `network`, `timeout`, 502, 503 and 504, waiting 1 s then 2 s (C-NET-3). Options (C-NET-2, C-OPT-1): `baseUrl` (default `https://pncp.gov.br`), `timeout` (default 10 s) and `userAgent` (default `brasil-interface/<version>`). Unknown option or bad value raises `invalid_argument` before any request. | listTenders, getOrgan | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `pncp.R9` | Check order (C-SIG-12): options first, then the argument (`query` in `listTenders` in field order `startDate`, `endDate`, `modality`, `page`, then `startDate <= endDate`; `cnpj` in `getOrgan`). First failure decides the error. | listTenders, getOrgan | C-SIG-12, C-OPT-1 | convention | n/a |

## Edge cases

- On 2026-12-30, `/consulta/v1/contratacoes/publicacao` returned HTTP `204 No Content` with an empty body for both future empty date ranges and pages past `totalPaginas`.
- On 2026-12-30, `tamanhoPagina=5` returned HTTP `400` (`must be greater than or equal to 10`).
- On 2026-12-30, `dataInicial > dataFinal` returned HTTP `422` (`Data Inicial deve ser anterior ou igual à Data Final`).
- On 2026-12-30, `codigoModalidadeContratacao=999` returned HTTP `404` (`Modalidade de contratação não encontrada.`).
- On 2026-12-30, `/api/pncp/v1/orgaos/00000000000000` returned HTTP `400` (`CNPJ inválido`), `/api/pncp/v1/orgaos/12abc34501de35` returned HTTP `400` (lowercase), and `/api/pncp/v1/orgaos/11222333000181` and `/api/pncp/v1/orgaos/12ABC34501DE35` returned HTTP `404` (`Ente não cadastrado.`) (DEC-554).

## Open points

1. Optional `listTenders` filters (`uf`, `codigoMunicipioIbge`, `cnpj`, `codigoModoDisputa`) are left out of this initial slice to keep the signature minimal (DEC-550).
2. CNPJ check-digit validation in `getOrgan` follows C-SIG-2 and is delegated to the PNCP API (HTTP 400 -> `invalid_input`).
