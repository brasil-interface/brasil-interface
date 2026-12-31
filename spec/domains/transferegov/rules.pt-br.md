# TransfereGov (`transferegov`)

> Catálogo (gerado, não editar): família `apis` · `transferegov.listActionPlans` (official, read)

## O que é

O TransfereGov expõe dados públicos de transferências especiais (*Emendas PIX*, Emenda Constitucional nº 105/2019, art. 166-A) por meio de uma API PostgREST 11.2.0. `listActionPlans` devolve planos de ação paginados sem campos de banco, agência ou conta (DEC-665, DEC-666, DEC-667, DEC-668). É um cliente de rede (`apis`), sem chave. Descoberta do endpoint creditada a `github.com/Mcp-Brasil/mcp-brasil` (MIT); nenhum código copiado.

## Fontes

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `transferegov-especiais-openapi` | TransfereGov Transferências Especiais OpenAPI (PostgREST 11.2.0) | 1 | https://api.transferegov.gestao.gov.br/transferenciasespeciais/ | read | Esquema OpenAPI oficial de `/transferenciasespeciais/plano_acao_especial` (EC 105/2019, art. 166-A). Recorte salvo em 2026-12-30. Descoberta do endpoint creditada a `github.com/Mcp-Brasil/mcp-brasil` (MIT); nenhum código copiado. |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `transferegov.listActionPlans` | network (`apis`) | `(query: ActionPlanQuery, options?) -> ActionPlanPage` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `transferegov.R1` | `query` é um objeto `ActionPlanQuery` (qualquer outro valor, inclusive `null`, gera `invalid_argument`, campo `query`). Chave desconhecida gera `invalid_argument` (campo com o nome da chave, C-OPT-1). `year`: ausente ou `null` significa sem filtro; se informado, deve ser um número inteiro (não booleano, texto ou fração) entre 2020 e 9999, senão `invalid_argument` (campo `year`). `beneficiaryCnpj`: ausente ou `null` significa sem filtro; se informado, deve ser texto válido (C-NORM-1) com até 256 pontos de código antes do corte (C-NORM-8); remove espaços das pontas (C-NORM-2), `.`, `/`, `-` e espaço ASCII (C-NORM-3), converte letras ASCII para maiúsculas (C-NORM-5) e exige `^[0-9A-Z]{12}[0-9]{2}$` (forma numérica ou alfanumérica, DEC-668), senão `invalid_argument` (campo `beneficiaryCnpj`). `page`: ausente ou `null` equivale a 1; se informado, deve ser um número inteiro entre 1 e 1000000, senão `invalid_argument` (campo `page`). | listActionPlans | C-OPT-1, C-NORM-1, C-NORM-2, C-NORM-3, C-NORM-5, C-NORM-8, DEC-666, DEC-668 | convention | n/a |
| `transferegov.R2` | `listActionPlans` faz um GET a `{baseUrl}/transferenciasespeciais/plano_acao_especial` com os parâmetros nesta ordem fixa: `select` com exatamente as 20 colunas não bancárias (excluindo as 7 colunas bancárias `codigo_banco_plano_acao`, `codigo_situacao_dado_bancario_plano_acao`, `nome_banco_plano_acao`, `numero_agencia_plano_acao`, `dv_agencia_plano_acao`, `numero_conta_plano_acao` e `dv_conta_plano_acao`, DEC-665), opcionalmente `ano_plano_acao=eq.<year>`, opcionalmente `cnpj_beneficiario_plano_acao=eq.<cnpj>`, `order=id_plano_acao.asc`, `limit=101` e `offset=<(page - 1) * 100>`. | listActionPlans | `transferegov-especiais-openapi` (paths./plano_acao_especial and definitions.plano_acao_especial); DEC-665, DEC-667 | official | read |
| `transferegov.R3` | A resposta de sucesso é uma lista JSON de objetos. Cada item vira `ActionPlan` com os 20 campos declarados (chave ausente ou tipo errado gera `upstream`). Apenas `policyAreas` (`codigo_descricao_areas_politicas_publicas_plano_acao`), `budgetDescription` (`descricao_programacao_orcamentaria_plano_acao`) e `impedimentReason` (`motivo_impedimento_plano_acao`) podem vir `null` (verificado ao vivo em 2026-12-30). `currentExpenseAmount` (`valor_custeio_plano_acao`) e `investmentAmount` (`valor_investimento_plano_acao`) são `decimal` (texto do número JSON sem zeros à direita na fração nem ponto final; expoente gera `upstream`). Os inteiros (`id`, `year`, `amendmentSequence`, `programId`) devem ser números inteiros JSON em `[0, 9007199254740991]` (`12.0` vale 12; negativo, fração, expoente ou acima do limite gera `upstream`). Campo inteiro que chega como `-0` gera `upstream`. Decimal que chega como `-0` ou `-0.0` vale `-0`. | listActionPlans | `transferegov-especiais-openapi` (definitions.plano_acao_especial.properties) | official | read |
| `transferegov.R4` | Paginação por lookahead (DEC-667): o cliente pede `limit=101` e `offset=(page - 1) * 100`. Se a resposta tiver mais de 100 linhas, `hasMore` é `true` e `items` contém as 100 primeiras; caso contrário, `hasMore` é `false` e `items` contém todas as linhas devolvidas. | listActionPlans | DEC-667 | convention | n/a |
| `transferegov.R5` | Uma consulta sem resultados (ou `offset` além do fim) devolve HTTP 200 `[]`, virando `{ items: [], hasMore: false }` (C-NULL-2). Verificado ao vivo em 2026-12-30. | listActionPlans | `transferegov-especiais-openapi` (paths./plano_acao_especial.get.responses.200); C-NULL-2 | official | read |
| `transferegov.R6` | Erros (C-ERR-2): falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 429 gera `rate_limited` com `retryAfter` do cabeçalho `Retry-After`; 404 gera `not_found`; 400, 5xx, 3xx (C-NET-6) ou corpo fora da forma do R3 geram `upstream`. | listActionPlans | C-ERR-2, C-NET-6 | convention | n/a |
| `transferegov.R7` | GET tenta de novo no máximo 2 vezes em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://api.transferegov.gestao.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). Opção desconhecida ou valor ruim gera `invalid_argument` antes de qualquer requisição. | listActionPlans | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `transferegov.R8` | Ordem de checagem (C-SIG-12): primeiro as opções, depois `query` e suas chaves desconhecidas, depois os campos na ordem `year`, `beneficiaryCnpj`, `page`. A primeira falha decide o erro. | listActionPlans | C-SIG-12, C-OPT-1 | convention | n/a |

## Casos de borda

- CNPJ mascarado (`11.222.333/0001-81`) é normalizado antes da consulta porque o PostgREST compara só a forma sem máscara (checagem ao vivo em 2026-12-30).
- CNPJ alfanumérico (`12.abc.345/01de-35`) é aceito após conversão para maiúsculas e remoção de separadores (DEC-668).
- Resposta com 101 linhas define `hasMore: true` e devolve os 100 primeiros itens (R4).
- Todas as 7 colunas de banco, agência e conta são excluídas de `select` e de `ActionPlan` (DEC-665).
- `policyAreas`, `budgetDescription` e `impedimentReason` podem ser `null`; os demais campos são obrigatórios e não nulos (checagem ao vivo em 2026-12-30).

## Exemplos

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `{}` | listActionPlans | `{ items: [2 rows], hasMore: false }` | R2, R3, R4 | derived | fixture `planos-acao-pagina` |
| `{"year": 2024, "beneficiaryCnpj": " 11.222.333/0001-81 ", "page": 1}` | listActionPlans | `{ items: [1 row], hasMore: false }` | R1, R2, R3 | derived | fixture `planos-acao-filtrado` |
| `{"beneficiaryCnpj": "12.abc.345/01de-35"}` | listActionPlans | `{ items: [1 row], hasMore: false }` | R1, R2, R3 | derived | fixture `planos-acao-alfa` |
| `{"year": 2099}` | listActionPlans | `{ items: [], hasMore: false }` | R5 | derived | fixture `planos-acao-vazio` |
| `{"year": 2024}` | listActionPlans | `{ items: [100 rows], hasMore: true }` | R4 | derived | fixture `planos-acao-mais-de-100` |
| `{"year": 2024, "page": 2}` | listActionPlans | `{ items: [1 row], hasMore: false }` | R2, R4 | derived | fixture `planos-acao-pagina-2` |
| `null` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"unknown": 1}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"year": 2019}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"beneficiaryCnpj": "123"}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |
| `{"page": 0}` | listActionPlans | error `invalid_argument` | R1 | convention | no request (empty fixture) |

## Pontos em aberto

1. A faixa de dados ao vivo verificada em 2026-12-30 cobre `ano_plano_acao` de 2020 a 2026 (`id_plano_acao` 3192 a 98172).
2. Todos os fixtures de conformidade em `spec/domains/transferegov/fixtures/` e `tools/replay/cases/transferegov.json` usam dados sintéticos.
