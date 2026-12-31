# BNDES Dados Abertos (`bndes`)

> Catálogo (gerado, não editar): família `apis` · `bndes.searchDatasets` (consensus, unconfirmed), `bndes.getDataset` (consensus, unconfirmed)

## O que é

O BNDES publica seu catálogo de dados abertos via API CKAN v3 em `https://dadosabertos.bndes.gov.br/api/3/action/`. `searchDatasets` busca conjuntos com tamanho de página fixo em 20, e `getDataset` consulta os metadados e recursos de um conjunto pelo slug ou UUID. Ambas buscam no catálogo CKAN e devolvem descrições e links de arquivos dos conjuntos de dados; não retornam empréstimos nem operações de financiamento. São funções de rede (`apis`), sem chave (DEC-570, DEC-571, DEC-572, DEC-573).

## Fontes

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `bndes-ckan-api` | BNDES Dados Abertos CKAN v3 API | 1 | https://dadosabertos.bndes.gov.br/api/3/action/ | read | Verified live on 2026-12-30 (`package_search` returned 47 datasets and 688 resources; `package_show` accepts slug or UUID and returns HTTP 404 JSON on unknown id). |
| `mcp-brasil` | Mcp-Brasil/mcp-brasil (MIT) | 3 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Endpoint discovery only. No code copied; every URL and field verified live. |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `bndes.searchDatasets` | network (`apis`) | `(query: record<BndesDatasetSearchQuery>, options?) -> record<BndesDatasetPage>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `bndes.getDataset` | network (`apis`) | `(name: string, options?) -> optional<record<BndesDataset>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `rate_limited`, `upstream` |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `bndes.R1` | `searchDatasets` recebe um registro `BndesDatasetSearchQuery` (`query` e `page` opcional). Se não for um objeto, gera `invalid_argument` (campo `query`). Chave desconhecida gera `invalid_argument` (campo com o nome da chave, C-OPT-1). `query` deve ser texto válido (C-NORM-1), com no máximo 256 pontos de código antes de aparar (C-NORM-8, DEC-345), aparado (C-NORM-2) e não vazio; qualquer violação gera `invalid_argument` (campo `query`). `page` ausente ou `null` vale `1`; se informado, deve ser um número inteiro (não booleano nem fracionário) de `1` a `450359962737049` (para que `(page - 1) * 20 <= 2^53 - 1`), senão gera `invalid_argument` (campo `page`). | searchDatasets | C-NORM-1, C-NORM-2, C-NORM-8, C-OPT-1, DEC-571 | convention | n/a |
| `bndes.R2` | `name` em `getDataset` é um texto (C-NORM-1; outro valor, ou texto com surrogate isolado, gera `invalid_input`, campo `name`). Mais de 256 pontos de código antes de aparar (C-NORM-8, DEC-345) gera `invalid_argument` (campo `name`). Aparado (C-NORM-2); vazio depois disso gera `invalid_argument` (campo `name`). | getDataset | C-NORM-1, C-NORM-2, C-NORM-8, DEC-345 | convention | n/a |
| `bndes.R3` | `searchDatasets` faz um GET a `{baseUrl}/api/3/action/package_search?q={texto}&rows=20&start={(page-1)*20}`. `getDataset` faz um GET a `{baseUrl}/api/3/action/package_show?id={name}`. Os valores `q` e `id` são codificados como valor de query RFC 3986: letras e dígitos ASCII e `-._~` ficam; qualquer outro byte UTF-8 vira `%XX` em maiúsculas. | searchDatasets, getDataset | `bndes-ckan-api`; `mcp-brasil` | consensus | unconfirmed |
| `bndes.R4` | A resposta de sucesso de `package_search` é um objeto JSON com `success: true` e objeto `result` contendo `count` (inteiro de 0 a 2^53 - 1) e lista `results`. Cada item vira `BndesDatasetSummary`: `id`, `name`, `title` (textos obrigatórios), `notes` (texto ou none), `link` (`url`, texto ou none; string vazia vira none), `organization` (`organization.title` quando `organization` é objeto com `title` texto, senão none quando `organization` é null), `modifiedAt` (`metadata_modified`, texto ou none) e `resourceCount` (`num_resources`, inteiro de 0 a 2^53 - 1). `hasMore` vale `start + len(results) < count`. Campo inteiro que chega como `-0` gera `upstream`. | searchDatasets | `bndes-ckan-api` (live 2026-12-30) | consensus | unconfirmed |
| `bndes.R5` | Em `getDataset`, HTTP 404 devolve `none` (C-NULL-1). Uma resposta de sucesso é um objeto JSON com `success: true` e objeto `result` que vira `BndesDataset`: `id`, `name`, `title`, `notes`, `link` (`url`, string vazia vira none), `organization` (`organization.title` ou none), `licenseTitle` (`license_title`, texto ou none), `modifiedAt` (`metadata_modified`, texto ou none), `tags` (lista dos textos `name` de cada item em `tags`) e `resources` (lista de `BndesDatasetResource`). Cada recurso tem `id`, `name`, `format` (textos obrigatórios), `resourceLink` (`url`, texto ou none; string vazia vira none), `description` (texto ou none), `size` (inteiro 0 a 2^53 - 1 ou none) e `lastModified` (`last_modified`, texto ou none). Checagem ao vivo de 2026-12-30 (688 recursos): 1 recurso veio com `url: ""`, `size: null` e `last_modified: null`; maior `size` observado foi `1213482601`. Campo inteiro que chega como `-0` gera `upstream`. | getDataset | `bndes-ckan-api` (live 2026-12-30), DEC-572 | consensus | unconfirmed |
| `bndes.R6` | Erros (C-ERR-2): falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 429 gera `rate_limited` com `retryAfter` do cabeçalho `Retry-After`; 404 gera `not_found` em `searchDatasets` e `none` em `getDataset`; 3xx (C-NET-6), 400, 5xx, `success != true`, campo obrigatório ausente ou corpo fora do formato de R4/R5 geram `upstream`. | searchDatasets, getDataset | C-ERR-2, C-NET-6 | convention | n/a |
| `bndes.R7` | GET tenta de novo no máximo 2 vezes, só em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://dadosabertos.bndes.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). Opção desconhecida ou valor ruim gera `invalid_argument` (campo com o nome da opção) antes de qualquer requisição. | searchDatasets, getDataset | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `bndes.R8` | Ordem de checagem (C-SIG-12): primeiro as opções, depois o argumento (`query` ou `name`). Em `BndesDatasetSearchQuery`, `query` é checado antes de `page`. A primeira falha decide o erro. | searchDatasets, getDataset | C-SIG-12, C-OPT-1 | convention | n/a |

## Casos de borda

- Checagem ao vivo em 2026-12-30 encontrou 1 de 688 recursos com `url: ""`, `size: null` e `last_modified: null`; `link` e `resourceLink` convertem `""` para `none`.
- `package_show` aceita slug `name` e UUID `id`, e responde HTTP 404 JSON com `success: false` quando não encontrado.
- `package_search` responde HTTP 200 com `count: 0, results: []` quando nada bate (inclusive para sintaxe como `[`).
- `page = 450359962737050` falha antes de qualquer requisição porque `(page - 1) * 20` passa de `2^53 - 1`.

## Exemplos

Veja `spec/domains/bndes/contract.json` para todos os fixtures sintéticos e casos de conformidade.

## Pontos em aberto

1. Todos os fixtures usam dados sintéticos para evitar metadados de terceiros ou PII no repositório.
