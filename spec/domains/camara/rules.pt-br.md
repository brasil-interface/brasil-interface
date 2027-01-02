# Câmara dos Deputados (`camara`)

> Catálogo (gerado, não editar): família `apis` · `camara.listDeputies` (consensus, unconfirmed), `camara.getDeputy` (consensus, unconfirmed), `camara.listBills` (consensus, unconfirmed), `camara.getBill` (consensus, unconfirmed)

## O que é

Dados legislativos públicos da API Dados Abertos v2 da Câmara dos Deputados: deputados federais e proposições legislativas. Cliente de rede (`apis`), sem chave (DEC-500, DEC-501).

A descoberta de endpoints usou `github.com/Mcp-Brasil/mcp-brasil` (MIT) como referência. Cada URL e campo de resposta foi verificado diretamente em `https://dadosabertos.camara.leg.br/api/v2`. Nenhum código foi copiado.

## Fontes

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `camara-dados-abertos-api` | Câmara dos Deputados Dados Abertos API v2 (OpenAPI) | 1 | https://dadosabertos.camara.leg.br/api/v2/api-docs | read | Especificação OpenAPI oficial e respostas ao vivo de `/deputados`, `/deputados/{id}`, `/proposicoes` e `/proposicoes/{id}`. Verificado em 2026-12-30. |
| `mcp-brasil-camara` | Mcp-Brasil/mcp-brasil (MIT) endpoint discovery reference | 3 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Referência apenas para descoberta de endpoints; URLs e campos verificados na API oficial v2 da Câmara. Nenhum código copiado. |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `camara.listDeputies` | network (`apis`) | `(uf: uf, options?) -> list<DeputySummary>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `camara.getDeputy` | network (`apis`) | `(deputyId: int, options?) -> optional<record<Deputy>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `rate_limited`, `upstream` |
| `camara.listBills` | network (`apis`) | `(billType: string, year: int, page: int, options?) -> record<BillPage>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `camara.getBill` | network (`apis`) | `(billId: int, options?) -> optional<record<Bill>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `rate_limited`, `upstream` |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `camara.R1` | Em `listDeputies`, `uf` é aparado, tem duas letras ASCII (sem diferença de maiúsculas) e é uma das 27 siglas. Qualquer outro valor gera `invalid_argument` (campo `uf`) antes de qualquer requisição (C-NORM-9). | listDeputies | C-NORM-9 | convention | n/a |
| `camara.R2` | Em `getDeputy` e `getBill`, `deputyId` e `billId` são inteiros de 1 a 2^53 - 1 (9007199254740991). Qualquer outro valor gera `invalid_argument` (campo `deputyId` ou `billId`) antes de qualquer requisição. | getDeputy, getBill | C-ERR-2 | convention | n/a |
| `camara.R3` | Em `listBills`, `billType` é um texto (C-NORM-1; outro valor ou surrogate isolado gera `invalid_input`, campo `billType`). Mais de 256 pontos de código antes de aparar gera `invalid_argument` (C-NORM-8). Aparado (C-NORM-2) e em maiúsculas ASCII (C-NORM-5), deve casar `^[A-Z]{1,10}$`; senão gera `invalid_argument` (campo `billType`). `year` é um inteiro de 1900 a 2199, inclusive; outro valor gera `invalid_argument` (campo `year`). `page` é um inteiro de 1 a 2^53 - 1 (9007199254740991), inclusive (padrão 1 em TS, Python, Ruby e Elixir); não inteiro gera `invalid_input`, e fora da faixa gera `invalid_argument` (campo `page`). | listBills | C-NORM-1, C-NORM-2, C-NORM-5, C-NORM-8 | convention | n/a |
| `camara.R4` | Endpoints (referência de descoberta: `github.com/Mcp-Brasil/mcp-brasil`, MIT; verificados na API oficial v2): `listDeputies` faz GET `{baseUrl}/api/v2/deputados?siglaUf={UF}&itens=100&ordem=ASC&ordenarPor=nome`; `getDeputy` faz GET `{baseUrl}/api/v2/deputados/{deputyId}`; `listBills` faz GET `{baseUrl}/api/v2/proposicoes?siglaTipo={BILLTYPE}&ano={year}&pagina={page}&itens=100&ordem=ASC&ordenarPor=id`; `getBill` faz GET `{baseUrl}/api/v2/proposicoes/{billId}` (DEC-500). | listDeputies, getDeputy, listBills, getBill | `camara-dados-abertos-api` (OpenAPI paths); `mcp-brasil-camara` (discovery) | consensus | unconfirmed |
| `camara.R5` | `listDeputies` lê `dados` (lista) e mapeia cada item para `DeputySummary`: `id` (`id`, inteiro >= 1), `name` (`nome`), `party` (`siglaPartido`), `uf` (`siglaUf`), `legislature` (`idLegislatura`, inteiro >= 0), `photo` (`urlFoto`, texto ou none) e `email` (`email`, texto ou none). Mantém a ordem do serviço. Lista vazia dá `[]` (C-NULL-2). Chave ausente ou tipo errado gera `upstream`. Um inteiro é lido do texto do número JSON: `144.0` vale 144; uma fração (`144.5`), um expoente, um número negativo, `-0` ou um acima de 2^53 - 1 gera `upstream` (DEC-585). | listDeputies | `camara-dados-abertos-api` (schema Deputado); fixture `deputies-rr` | consensus | unconfirmed |
| `camara.R6` | `getDeputy` lê `dados` (objeto) e mapeia para `Deputy`: `id`, `name` (`ultimoStatus.nome`), `civilName` (`nomeCivil`), `party` (`ultimoStatus.siglaPartido`), `uf` (`ultimoStatus.siglaUf`), `legislature` (`ultimoStatus.idLegislatura`), `status` (`ultimoStatus.situacao`, opcional), `email` (`ultimoStatus.email`, ou `ultimoStatus.gabinete.email` quando `ultimoStatus.email` é `null` e `gabinete` é objeto; opcional; quando `ultimoStatus.email` é texto, `gabinete` ainda precisa ser objeto ou `null`, e o seu `email` não é lido), `photo` (`ultimoStatus.urlFoto`, opcional), `education` (`escolaridade`, opcional), `birthUf` (`ufNascimento`, opcional), `birthCity` (`municipioNascimento`, opcional) e `website` (`urlWebsite`, opcional). `cpf` e `dataNascimento` são omitidos (DEC-501). Chave ausente ou tipo errado gera `upstream`. Um inteiro é lido do texto do número JSON: `144.0` vale 144; uma fração (`144.5`), um expoente, um número negativo, `-0` ou um acima de 2^53 - 1 gera `upstream` (DEC-585). | getDeputy | `camara-dados-abertos-api` (schemas DeputadoID, DeputadoUltimoStatus); fixtures `deputy-220538`, `deputy-204554` | consensus | unconfirmed |
| `camara.R7` | `listBills` devolve `BillPage`: `items` (de `dados`, lista de `BillSummary`, mantendo a ordem do serviço; lista vazia dá `[]`, C-NULL-2) e `hasMore` (`true` se `links` contiver objeto com `rel == "next"`, senão `false`; não busca as próximas páginas). `BillSummary` tem `id` (>= 1), `billType` (`siglaTipo`), `typeCode` (`codTipo`, >= 0), `number` (`numero`, >= 0), `year` (`ano`, >= 0), `summary` (`ementa`) e `presentedAt` (`dataApresentacao`, opcional). `getBill` lê `dados` (objeto) e mapeia os mesmos campos mais `typeDescription` (`descricaoTipo`, opcional), `detailedSummary` (`ementaDetalhada`, opcional), `keywords` (`keywords`, opcional), `status` (`statusProposicao.descricaoSituacao` se `statusProposicao` for objeto, senão none), `statusBody` (`statusProposicao.siglaOrgao` se `statusProposicao` for objeto, senão none) e `fullText` (`urlInteiroTeor`, opcional). Chave ausente ou tipo errado (inclusive `links` ou `rel`) gera `upstream`. Um inteiro é lido do texto do número JSON: `144.0` vale 144; uma fração (`144.5`), um expoente, um número negativo, `-0` ou um acima de 2^53 - 1 gera `upstream` (DEC-585). | listBills, getBill | `camara-dados-abertos-api` (schema ProposicaoRetornoPrincipal e `/proposicoes/{id}`); fixtures `bills-pec-2023`, `bills-pl-2024-p1`, `bills-pl-2024-p999`, `bill-2196833` | consensus | unconfirmed |
| `camara.R8` | Sem resultado e erros (C-ERR-2): `getDeputy` e `getBill` recebem 404 e devolvem none (C-NULL-1). `listDeputies` e `listBills` recebem 404 e geram `not_found`. Falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 429 gera `rate_limited` com `retryAfter` de `Retry-After`; 400, 5xx, 3xx (nunca seguido, C-NET-6), qualquer outro status fora de 2xx e corpo fora do formato geram `upstream`. | listDeputies, getDeputy, listBills, getBill | C-ERR-2, C-NULL-1, C-NET-6 | convention | n/a |
| `camara.R9` | GET tenta de novo no máximo 2 vezes em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://dadosabertos.camara.leg.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). Opção desconhecida ou valor ruim gera `invalid_argument` antes de qualquer requisição. | listDeputies, getDeputy, listBills, getBill | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `camara.R10` | Ordem de checagem (C-SIG-12): primeiro as opções, depois os parâmetros na ordem da assinatura (`billType`, `year` e depois `page` em `listBills`). A primeira falha decide o erro. | listDeputies, getDeputy, listBills, getBill | C-SIG-12, C-OPT-1 | convention | n/a |

## Casos de borda

- Deputados em exercício trazem `ultimoStatus.email: null` em `/deputados/{id}` e colocam o e-mail institucional em `ultimoStatus.gabinete.email` (DEC-501).
- `cpf` e `dataNascimento` são omitidos de `Deputy` e removidos dos fixtures gravados (DEC-501).
- Ex-deputados (ex.: `204554`) trazem `email: null` tanto em `ultimoStatus` quanto em `gabinete`.
- `listDeputies` pede `itens=100` sem `idLegislatura`/`dataInicio`: segundo a OpenAPI, isso retorna apenas deputados em exercício (SP tem 70, `x-total-count: 70`, sem link `next`).
- `listBills` pagina com `pagina={page}&itens=100` (ex.: `PL` 2024 tem `x-total-count: 4465`, 45 páginas, `hasMore: true` na página 1). Uma página além do fim (`pagina=999`) devolve HTTP 200 com `dados: []` e apenas link `self` (`items: [], hasMore: false`).

## Pontos em aberto

1. Filtros opcionais (`legislature`, `name`, `number`, `limit`) ficaram de fora (DEC-500) para manter todas as 10 linguagens apenas com `ClientOptions` sem alterar os geradores compartilhados.
2. Os fixtures `deputy-*.json` removem `cpf` e `dataNascimento` antes de gravar no repositório.
3. Suporte genérico a registros de entrada com campos `int`/`optional<int>` em `tools/codegen/` ficou fora deste PR; `listBills` usa 3 parâmetros posicionais (`billType`, `year`, `page`) com padrão `1` em TS, Python, Ruby e Elixir (DEC-500).
