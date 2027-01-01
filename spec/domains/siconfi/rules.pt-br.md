# SICONFI (`siconfi`)

> Catálogo (gerado, não editar): família `apis` · `siconfi.listEntities` (consensus, unconfirmed), `siconfi.getRreo` (consensus, unconfirmed), `siconfi.getRgf` (consensus, unconfirmed), `siconfi.getDca` (consensus, unconfirmed)

## O que é

O SICONFI (Tesouro Nacional) publica os entes federativos e os demonstrativos fiscais RREO, RGF e DCA em uma API ORDS pública sem chave (DEC-520 a DEC-523). A descoberta dos endpoints usou `github.com/Mcp-Brasil/mcp-brasil` (MIT) como referência, sem cópia de código.

## Fontes

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `siconfi-api-swagger` | SICONFI API Swagger 2.0 specification (siconfi.yaml) | 1 | https://apidatalake.tesouro.gov.br/docs/siconfi.yaml | read | Saved in `spec/evidence/siconfi-api-swagger.yaml` on 2026-12-29. |
| `siconfi-api-live` | SICONFI ORDS live API responses | 1 | https://apidatalake.tesouro.gov.br/ords/siconfi/tt/ | read | Verified live 2026-12-29 for `/entes`, `/rreo`, `/rgf`, and `/dca`. |
| `mcp-brasil-siconfi` | Mcp-Brasil/mcp-brasil (MIT) | 2 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Endpoint discovery reference only; no code copied. |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `siconfi.listEntities` | network (`apis`) | `() -> list<SiconfiEntity>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `siconfi.getRreo` | network (`apis`) | `(query: record<RreoQuery>) -> list<RreoEntry>`, com `RreoQuery = { year: int, period: int, entityCode: int, statementType: optional<enum<standard,simplified>>, annex: optional<string> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `siconfi.getRgf` | network (`apis`) | `(query: record<RgfQuery>) -> list<RgfEntry>`, com `RgfQuery = { year: int, period: int, entityCode: int, power: string, periodicity: optional<enum<quadrimestral,semestral>>, statementType: optional<enum<standard,simplified>>, annex: optional<string> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `siconfi.getDca` | network (`apis`) | `(query: record<DcaQuery>) -> list<DcaEntry>`, com `DcaQuery = { year: int, entityCode: int, annex: optional<string> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `siconfi.R1` | Os clientes acessam a API ORDS pública do SICONFI em `{baseUrl}/ords/siconfi/tt` (padrão `https://apidatalake.tesouro.gov.br`), sem chave. A descoberta dos endpoints usou `github.com/Mcp-Brasil/mcp-brasil` (MIT) como referência, sem cópia de código; URLs, parâmetros e campos foram verificados na especificação oficial e na API ao vivo (DEC-520). | listEntities, getRreo, getRgf, getDca | `siconfi-api-swagger` (info, paths); `mcp-brasil-siconfi` (discovery only) | official | read |
| `siconfi.R2` | Toda resposta de sucesso é um objeto JSON ORDS com a lista `items` e o booleano `hasMore`. Enquanto `hasMore` for `true`, o cliente faz novo GET na mesma URL em `{baseUrl}` com `offset` somando o número de itens já recebidos, ignorando `links[].href` (que expõe hostname interno Oracle VCN). `hasMore: true` com `items` vazio, ou mais de 20 páginas, gera `upstream` (DEC-521). | listEntities, getRreo, getRgf, getDca | `siconfi-api-swagger` (info); live `/dca?an_exercicio=2023&id_ente=1` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R3` | `listEntities` faz GET em `{baseUrl}/ords/siconfi/tt/entes`. Cada item vira `SiconfiEntity`: `ibgeCode` (`cod_ibge`, contagem), `name` (`ente`), `isCapital` (`capital` aparado: `"1"` vira `true`, `"0"` vira `false`, outro valor gera `upstream`), `region` (`regiao`), `uf` (`uf`, texto ou none; `null` para a União), `sphere` (`esfera`), `year` (`exercicio`, contagem), `population` (`populacao`, contagem) e `cnpj` (`cnpj`). Estes nomes e tipos seguem a API ao vivo onde divergem do Swagger (DEC-522). | listEntities | `siconfi-api-swagger` (/entes); live `/entes` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R4` | `getRreo(query, options?)` recebe `RreoQuery` (`year`, `period`, `entityCode`, `statementType` opcional e `annex` opcional) e faz GET em `{baseUrl}/ords/siconfi/tt/rreo` com `an_exercicio`, `nr_periodo`, `co_tipo_demonstrativo` (`RREO` para `statementType: standard`, padrão; `RREO Simplificado` para `simplified`) e `id_ente`, além de `no_anexo` quando `annex` é informado. `year` é inteiro de 1 a 9999; `period` de 1 a 6; `entityCode` de 1 a 9999999. Cada item vira `RreoEntry` com `esfera` e `valor` como `decimal` assinado (DEC-522, DEC-523). | getRreo | `siconfi-api-swagger` (/rreo); live `/rreo` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R5` | `getRgf(query, options?)` recebe `RgfQuery` (`year`, `period`, `entityCode`, `power`, `periodicity` opcional, `statementType` opcional e `annex` opcional) e faz GET em `{baseUrl}/ords/siconfi/tt/rgf` com `an_exercicio`, `in_periodicidade` (`Q` para `periodicity: quadrimestral`, padrão; `S` para `semestral`), `nr_periodo`, `co_tipo_demonstrativo` (`RGF` para `statementType: standard`, padrão; `RGF Simplificado` para `simplified`), `co_poder` e `id_ente`, além de `no_anexo` quando `annex` é informado. `year` é inteiro de 1 a 9999; `period` de 1 a 3 (ou 1 a 2 se `semestral`); `entityCode` de 1 a 9999999. `power` tem no máximo 256 pontos de código antes do corte (C-NORM-8) e é texto aparado em maiúsculas ASCII: `E`, `L`, `J`, `M` ou `D`; qualquer outro valor, inclusive um que não seja texto ou não seja texto válido, gera `invalid_argument` (C-NORM-1). Cada item vira `RgfEntry` com `esfera` e `valor` como `decimal` assinado (DEC-522, DEC-523). | getRgf | `siconfi-api-swagger` (/rgf); live `/rgf` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R6` | `getDca(query, options?)` recebe `DcaQuery` (`year`, `entityCode`, `annex` opcional) e faz GET em `{baseUrl}/ords/siconfi/tt/dca` com `an_exercicio` e `id_ente`, além de `no_anexo` quando `annex` é informado. `year` é inteiro de 1 a 9999; `entityCode` de 1 a 9999999. Cada item vira `DcaEntry` com `valor` como `decimal` assinado (DEC-522, DEC-523). | getDca | `siconfi-api-swagger` (/dca); live `/dca` (2026-12-29) | consensus | unconfirmed |
| `siconfi.R7` | Quando `annex` é fornecido, deve ser texto (outro tipo gera `invalid_argument`, campo `annex`), ter no máximo 256 pontos de código antes do corte (C-NORM-8) e não ficar vazio após aparar (C-NORM-2); caso contrário gera `invalid_argument` (campo `annex`). Valores de query são codificados em percent-encoding RFC 3986 (espaço como `%20`). | getRreo, getRgf, getDca | C-NORM-1, C-NORM-2, C-NORM-8, C-OPT-1 | convention | n/a |
| `siconfi.R8` | Um `items` vazio retorna lista vazia (C-NULL-2). Contagem é inteiro JSON sem expoente nem fração não zero, de 0 a 2^53 - 1. `decimal` é o texto do número JSON (positivo, negativo ou zero), sem zeros finais na fração e sem ponto final; expoente ou tipo errado gera `upstream`. Campo ausente ou de tipo errado gera `upstream`. Campo inteiro que chega como `-0` gera `upstream`. Decimal que chega como `-0` ou `-0.0` vale `-0`. | listEntities, getRreo, getRgf, getDca | C-NULL-2, brasilApi.R18, bcbFocus.R3 | convention | n/a |
| `siconfi.R9` | Erros (C-ERR-2): falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 429 gera `rate_limited` com `retryAfter` do cabeçalho `Retry-After`; 404 gera `not_found`; 5xx, 400, 3xx (C-NET-6) e corpo inválido geram `upstream`. GET tenta de novo no máximo 2 vezes em `network`, `timeout`, 502, 503 e 504 (esperas de 1 s e 2 s, C-NET-3). Opções de cliente (C-NET-2): `baseUrl` (padrão `https://apidatalake.tesouro.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). | listEntities, getRreo, getRgf, getDca | C-ERR-2, C-NET-2, C-NET-3, C-NET-6, C-OPT-1 | convention | n/a |
| `siconfi.R10` | Ordem de checagem (C-SIG-12, DEC-366): primeiro as opções de cliente, depois os campos do registro de consulta na ordem declarada (em `getRgf`, `periodicity` define o limite de `period`). A primeira falha decide o erro, antes de qualquer requisição. | listEntities, getRreo, getRgf, getDca | C-SIG-12, C-OPT-1, DEC-366 | convention | n/a |

## Casos de borda

- `/entes`: `capital` vem preenchido com espaços (`"0  "`, `"1  "`); a União (`cod_ibge: 1`) tem `uf: null`; estados têm `uf: "BR"`.
- `/dca` da União (`id_ente: 1`, 2023) pagina em 2 páginas (`hasMore: true`, 5.849 linhas). `links[].href` aponta para host interno e é ignorado.
- `valor` monetário pode ser negativo, zero, inteiro ou fracionário.

## Exemplos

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

## Pontos em aberto

- Apenas `/entes`, `/rreo`, `/rgf` e `/dca` estão no escopo; MSC e `extrato_entregas` ficam para depois.
