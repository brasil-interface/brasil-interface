# IPEADATA (`ipeadata`)

> Catálogo (gerado, não editar): família `apis` · `ipeadata.getMetadata` (consensus, unconfirmed), `ipeadata.getValues` (consensus, unconfirmed)

## O que é

O IPEADATA publica séries temporais públicas brasileiras macroeconômicas, regionais e sociais por meio de um serviço OData v4, sem chave e sem dados pessoais. `getMetadata` lê os metadados de uma série e `getValues` lê todas as observações de um código de série (DEC-530). A descoberta dos endpoints teve referência em `github.com/Mcp-Brasil/mcp-brasil` (MIT); todas as URLs, entidades e campos foram verificados diretamente em `https://www.ipeadata.gov.br/api/odata4` em 2026-12-29.

## Fontes

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `ipeadata-odata4-metadata` | IPEADATA OData v4 service metadata ($metadata) | 1 | https://www.ipeadata.gov.br/api/odata4/$metadata | read | Gives entity types Metadados and Valor and function imports Metadados(SERCODIGO) and ValoresSerie(SERCODIGO). Fetched 2026-12-29. |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `ipeadata.getMetadata` | network (`apis`) | `(seriesCode: string, options?) -> optional<record<SeriesMetadata>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `ipeadata.getValues` | network (`apis`) | `(seriesCode: string, options?) -> list<SeriesValue>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `ipeadata.R1` | `seriesCode` é um texto (C-NORM-1; outro valor, ou texto com surrogate isolado, gera `invalid_input`, campo `seriesCode`). Mais de 256 pontos de código no texto como veio, antes de tirar os espaços (C-NORM-8), gera `invalid_argument` (campo `seriesCode`). Tira os espaços das pontas (C-NORM-2). Vazio depois disso gera `invalid_argument` (campo `seriesCode`). A caixa é preservada como veio (C-NORM-5 não se aplica); o serviço aceita minúsculas (checagem ao vivo de 2026-12-29: `precos12_ipca12` devolveu `PRECOS12_IPCA12`). | getMetadata, getValues | C-NORM-1, C-NORM-2, C-NORM-8, C-ERR-2; live check 2026-12-29 | convention | n/a |
| `ipeadata.R2` | `getMetadata` faz um GET a `{baseUrl}/api/odata4/Metadados('<valor>')` e `getValues` faz um GET a `{baseUrl}/api/odata4/ValoresSerie(SERCODIGO='<valor>')`. `<valor>` é o código da série com cada aspa simples dobrada (literal de texto OData) e depois codificado em UTF-8 segundo RFC 3986: letras e dígitos ASCII e `-._~` ficam; qualquer outro byte vira `%XX` maiúsculo (aspa vira `%27`). Descoberta de endpoints com referência a `github.com/Mcp-Brasil/mcp-brasil` (MIT); URLs e campos verificados diretamente na API oficial em 2026-12-29. | getMetadata, getValues | `ipeadata-odata4-metadata` (FunctionImport Metadados, ValoresSerie); live checks 2026-12-29 | convention | unconfirmed |
| `ipeadata.R3` | A resposta de sucesso de `getMetadata` é um objeto JSON com a lista `value`. Lista vazia devolve none (C-NULL-1). Mais de um item gera `upstream`. O único item vira `SeriesMetadata`: `code` (`SERCODIGO`, texto obrigatório), `name` (`SERNOME`, texto ou none), `comment` (`SERCOMENTARIO`, texto ou none), `updatedAt` (`SERATUALIZACAO`, texto ISO ou none), `base` (`BASNOME`, texto ou none), `sourceAcronym` (`FNTSIGLA`, texto ou none), `sourceName` (`FNTNOME`, texto ou none), `sourceUrl` (`FNTURL`, texto ou none), `frequency` (`PERNOME`, texto ou none), `unit` (`UNINOME`, texto ou none), `multiplier` (`MULNOME`, texto ou none), `status` (`SERSTATUS`, texto ou none), `themeCode` (`TEMCODIGO`, inteiro Edm.Int32 obrigatório de -2147483648 a 2147483647, escrito sem expoente e com zeros opcionais após o ponto), `countryCode` (`PAICODIGO`, texto ou none) e `numeric` (`SERNUMERICA`, booleano ou none). Chave ausente ou tipo errado gera `upstream`; ausência não é `null`. `TEMCODIGO` que chega como `-0` ou `-0.0` gera `upstream`. Checagem ao vivo em 2026-12-29: `PRECOS12_IPCA12` traz `MULNOME: null`; `ABATECAPRINOS` traz `MULNOME: null`, `SERSTATUS: null` e `PAICODIGO: null`. | getMetadata | `ipeadata-odata4-metadata` (EntityType Metadados); fixtures `meta-ipca`, `meta-abatecaprinos` | consensus | unconfirmed |
| `ipeadata.R4` | A resposta de sucesso de `getValues` é um objeto JSON com a lista `value`, devolvida na ordem do serviço (sem paginação). Cada item vira `SeriesValue`: `code` (`SERCODIGO`, texto obrigatório), `date` (`VALDATA`, texto ISO `YYYY-MM-DD` exato ou seguido de `T`, devolvido como a data `YYYY-MM-DD` validada no calendário), `value` (`VALVALOR`, número JSON ou `null` -> none) como `decimal` em notação decimal simples sem zeros supérfluos e sem ponto final (expoentes `e`/`E` com `|exp| <= 324` são expandidos exatamente, pois `Edm.Double` emite valores como `7.6183E-09` -> `0.0000000076183`; `-0` vira `0`; `|exp| > 324` gera `upstream`; DEC-530), `territoryLevel` (`NIVNOME`, texto obrigatório; `""` em séries macroeconômicas) e `territoryCode` (`TERCODIGO`, texto obrigatório; `""` em séries macroeconômicas). Chave ausente ou tipo errado gera `upstream`; ausência não é `null`. | getValues | `ipeadata-odata4-metadata` (EntityType Valor); fixtures `valores-ipca-recorte`, `valores-abatecaprinos-recorte` | consensus | unconfirmed |
| `ipeadata.R5` | Uma série inexistente ou sem observações responde HTTP 200 com `value: []`: `getMetadata` devolve none (C-NULL-1) e `getValues` devolve lista vazia (C-NULL-2). Checagem ao vivo de 2026-12-29: `NAO_EXISTE_XYZ` e `PRECOS12''X` voltaram `{"value": []}` com HTTP 200 em ambos os endpoints. | getMetadata, getValues | C-NULL-1, C-NULL-2; fixtures `meta-vazio`, `meta-aspas`, `valores-vazio`, `valores-aspas` | consensus | unconfirmed |
| `ipeadata.R6` | Erros (C-ERR-2): falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 429 gera `rate_limited` com `retryAfter` do cabeçalho `Retry-After`; 404 gera `not_found`; 5xx, 400, qualquer outro status fora de 2xx incluindo 3xx (C-NET-6) e corpo fora da forma de R3/R4 geram `upstream`. | getMetadata, getValues | C-ERR-2; C-NET-6; fixtures `meta-500-sintetico`, `valores-404-sintetico` | convention | n/a |
| `ipeadata.R7` | GET tenta de novo no máximo 2 vezes, só em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://www.ipeadata.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). Opção desconhecida ou valor ruim gera `invalid_argument` (campo com o nome da opção) antes de qualquer requisição. | getMetadata, getValues | C-NET-2; C-NET-3; C-OPT-1 | convention | n/a |
| `ipeadata.R8` | Ordem de checagem (C-SIG-12): primeiro as opções, depois `seriesCode`. A primeira falha decide o erro. | getMetadata, getValues | C-SIG-12; C-OPT-1 | convention | n/a |

## Casos de borda

- `precos12_ipca12` é enviado como veio e associado pelo serviço a `PRECOS12_IPCA12` (R1).
- `PRECOS12'X` é codificado como `PRECOS12%27%27X` e volta vazio (R2, R5).
- `VALVALOR` em `PRECOS12_IPCA12` começa em `7.6183E-09`, expandido para `"0.0000000076183"` (R4, DEC-530).
- Séries regionais como `ABATECAPRINOS` preenchem `territoryLevel` (`"Estados"`) e `territoryCode` (`"26"`) e emitem inteiros com `.0` (`64360.0` -> `"64360"`).
- `SERSTATUS` e `PAICODIGO` podem ser `null` (observado em `ABATECAPRINOS`); `MULNOME` é `null` em `PRECOS12_IPCA12`.

## Exemplos

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `"PRECOS12_IPCA12"` | getMetadata | `SeriesMetadata` do IPCA (`themeCode: 9`, `multiplier: null`, `numeric: true`) | R2, R3 | derived | fixture `meta-ipca` |
| `"NAO_EXISTE_XYZ"` | getMetadata | `null` | R3, R5 | derived | fixture `meta-vazio` |
| `"PRECOS12_IPCA12"` | getValues | 3 pontos começando em `1979-12-01` -> `"0.0000000076183"` | R2, R4 | derived | fixture `valores-ipca-recorte` |
| `"ABATECAPRINOS"` | getValues | 3 pontos regionais (`"Estados"`, códigos `"26"`, `"15"`, `"24"`) | R2, R4 | derived | fixture `valores-abatecaprinos-recorte` |
| `"NAO_EXISTE_XYZ"` | getValues | `[]` | R4, R5 | derived | fixture `valores-vazio` |
| `""` | getMetadata | erro `invalid_argument` | R1 | convention | sem requisição |
| `"PRECOS12_IPCA12"` | getValues | erro `not_found` | R6 | convention | fixture `valores-404-sintetico` |

## Pontos em aberto

1. Os fixtures com observações reais guardam as 3 primeiras linhas de cada série ao vivo (gravadas em 2026-12-29), não a série completa.
2. `getValues` devolve todas as observações da série sem paginação nem filtros (DEC-530).
3. No `$metadata`, `<Function Name="ValoresSerie">` declara tipo de retorno singular `Ipeadata.OData4.Models.Valor`, enquanto a resposta ao vivo devolve uma coleção em `{"value": [...]}`.
