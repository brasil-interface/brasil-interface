# Senado Federal (`senado`)

> Catálogo (gerado, não editar): família `apis` · `senado.listSenators` (consensus, unconfirmed), `senado.getSenator` (consensus, unconfirmed), `senado.getMatter` (consensus, unconfirmed)

## O que é

Cliente de dados públicos (`apis`, sem chave) para a API de Dados Abertos do Senado Federal (DEC-510, DEC-511, DEC-512). A descoberta de endpoints usou `github.com/Mcp-Brasil/mcp-brasil` (MIT) como referência; cada URL e campo foi verificado diretamente em `https://legis.senado.leg.br/dadosabertos` e nos XSDs oficiais em 2026-12-29, sem cópia de código.

## Fontes

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `senado-dados-abertos-api` | Senado Federal Dados Abertos REST API | 1 | https://legis.senado.leg.br/dadosabertos | unconfirmed | Checagem ao vivo em 2026-12-29: `/senador/lista/atual.json`, `/senador/{code}.json` e `/processo?codigoMateria={code}` (`Accept: application/json`; sem marca de depreciação em `/v3/api-docs`). Descoberta de endpoints com referência a `github.com/Mcp-Brasil/mcp-brasil` (MIT). |
| `senado-dados-abertos-xsd` | Senado Federal Dados Abertos XSD e OpenAPI (`DetalheParlamentarv6`, `/v3/api-docs`) | 1 | https://legis.senado.leg.br/dadosabertos/dados/DetalheParlamentarv6.xsd | read | Baixado em 2026-12-29. Confirma tipos e `minOccurs="0"` nos campos opcionais de senador e o esquema de `/dadosabertos/processo`. |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `senado.listSenators` | network (`apis`) | `() -> list<Senator>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `senado.getSenator` | network (`apis`) | `(code: int) -> optional<record<Senator>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `senado.getMatter` | network (`apis`) | `(code: int) -> optional<record<Matter>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `senado.R1` | O argumento `code` de `getSenator` e `getMatter` é um inteiro de 1 a 2^53 - 1 (9007199254740991). Qualquer outro valor gera `invalid_argument` (campo `code`) antes de qualquer requisição (DEC-512, mesmo limite de `bcbSgs.R1`). | getSenator, getMatter | C-ERR-2; DEC-512 | convention | n/a |
| `senado.R2` | `listSenators` faz um GET em `{baseUrl}/dadosabertos/senador/lista/atual.json`. | listSenators | `senado-dados-abertos-api` (GET `/dadosabertos/senador/lista/atual.json`, ao vivo 2026-12-29) | consensus | unconfirmed |
| `senado.R3` | `getSenator` faz um GET em `{baseUrl}/dadosabertos/senador/{code}.json`. | getSenator | `senado-dados-abertos-api` (GET `/dadosabertos/senador/{code}.json`, ao vivo 2026-12-29) | consensus | unconfirmed |
| `senado.R4` | `getMatter` faz um GET em `{baseUrl}/dadosabertos/processo?codigoMateria={code}` com `Accept: application/json` (DEC-510). | getMatter | `senado-dados-abertos-api` (GET `/dadosabertos/processo?codigoMateria={code}`, ao vivo 2026-12-29) | consensus | unconfirmed |
| `senado.R5` | A resposta de sucesso de `listSenators` é um objeto JSON com o objeto `ListaParlamentarEmExercicio`, contendo o objeto `Parlamentares` e a lista `Parlamentar`. Cada item é um objeto com `IdentificacaoParlamentar` que vira `Senator`: `code` (`CodigoParlamentar`, texto), `name` (`NomeParlamentar`, texto), `fullName` (`NomeCompletoParlamentar`, texto), `gender` (`SexoParlamentar`, texto), `party` (`SiglaPartidoParlamentar`, texto opcional), `uf` (`UfParlamentar`, texto), `photo` (`UrlFotoParlamentar`, texto opcional), `page` (`UrlPaginaParlamentar`, texto opcional) e `email` (`EmailParlamentar`, texto opcional; ausente em 1 dos 81 senadores em 2026-12-29). Campo opcional ausente ou `null` vira none. A lista mantém a ordem devolvida pelo serviço. Qualquer forma diferente ou campo obrigatório ausente gera `upstream`. | listSenators | `senado-dados-abertos-xsd` (`DetalheParlamentarv6.xsd`); `senado-dados-abertos-api` (fixture `senadores-atual-recorte`) | consensus | unconfirmed |
| `senado.R6` | A resposta de sucesso de `getSenator` é um objeto JSON com o objeto `DetalheParlamentar`. Se `Parlamentar` estiver ausente ou for `null`, o resultado é none (DEC-511; checagem ao vivo de 2026-12-29: `/senador/999999999.json` responde HTTP 200 só com metadados). Caso contrário, `Parlamentar` é um objeto com `IdentificacaoParlamentar`, convertido para `Senator` como em `senado.R5`. Qualquer outra forma gera `upstream`. | getSenator | `senado-dados-abertos-xsd` (`DetalheParlamentarv6.xsd`); `senado-dados-abertos-api` (fixtures `senador-5672`, `senador-5257`, `senador-999999999`) | consensus | unconfirmed |
| `senado.R7` | A resposta de sucesso de `getMatter` é uma lista JSON. Lista vazia (`[]`) retorna none (DEC-511; checagem ao vivo de 2026-12-29: `/processo?codigoMateria=999999999` responde HTTP 200 `[]`). Mais de 1 item gera `upstream` (DEC-511; em 5.768 processos ativos com `tramitando=S`, não houve duplicata de `codigoMateria`). O item único é um objeto convertido para `Matter`: `id` (`id`, inteiro de 1 a 2^53 - 1), `code` (`codigoMateria`, inteiro de 1 a 2^53 - 1), `identification` (`identificacao`, texto), `inProgress` (`tramitando`: `"Sim"` vira `true`, `"Não"` vira `false`, outro valor gera `upstream`), `documentType` (`tipoDocumento`, texto opcional), `summary` (`ementa`, texto opcional), `author` (`autoria`, texto opcional), `presentedOn` (`dataApresentacao`, data ISO opcional `YYYY-MM-DD`; data inválida gera `upstream`), `currentStatus` (`situacaoAtual`, texto opcional; ausente em 60 de 5.768 processos ativos) e `document` (`urlDocumento`, texto opcional; ausente em 273 de 5.768 processos ativos). Campo opcional ausente ou `null` vira none. Qualquer outra forma gera `upstream`. | getMatter | `senado-dados-abertos-xsd` (`/v3/api-docs` schema `processo`); `senado-dados-abertos-api` (fixtures `materia-160000`, `materia-150000`, `materia-999999999`) | consensus | unconfirmed |
| `senado.R8` | Erros (C-ERR-2): falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 429 gera `rate_limited` com `retryAfter` do cabeçalho `Retry-After`; 404 gera `not_found`; 3xx (C-NET-6), 400, 5xx, qualquer outro status diferente de 200 e corpo fora da forma de R5, R6 ou R7 geram `upstream`. | listSenators, getSenator, getMatter | C-ERR-2; C-NET-6 | convention | n/a |
| `senado.R9` | GET tenta de novo no máximo 2 vezes, só em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://legis.senado.leg.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). Opção desconhecida ou valor ruim gera `invalid_argument` (campo com o nome da opção) antes de qualquer requisição. | listSenators, getSenator, getMatter | C-NET-2; C-NET-3; C-OPT-1 | convention | n/a |
| `senado.R10` | Ordem de checagem (C-SIG-12): primeiro as opções, depois `code`. A primeira falha decide o erro. | getSenator, getMatter | C-SIG-12; C-OPT-1 | convention | n/a |

## Casos de borda

- `Parlamentar` ausente em HTTP 200 (`getSenator`) ou `[]` em HTTP 200 (`getMatter`) retorna `none` (DEC-511).
- Mais de 1 item em `/dadosabertos/processo?codigoMateria={code}` gera `upstream` (DEC-511).
- `EmailParlamentar` está ausente em 1 dos 81 senadores em exercício (`5257`, Renzo Braz) na checagem de 2026-12-29.
- `code` igual a `0`, `-1`, `9007199254740992`, texto ou `null` gera `invalid_argument` antes de qualquer requisição.
- `tramitando` aceita só `"Sim"` e `"Não"`; outro valor gera `upstream`.
- `Senator` omite `DataNascimento`, `Naturalidade` e `EnderecoParlamentar` (DEC-512).

## Exemplos

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `()` | listSenators | `[Senator(5672), Senator(5257)]` | R2, R5 | derived | fixture `senadores-atual-recorte` |
| `5672` | getSenator | `Senator(5672)` | R3, R6 | derived | fixture `senador-5672` |
| `5257` | getSenator | `Senator(5257, email: null)` | R3, R6 | derived | fixture `senador-5257` |
| `999999999` | getSenator | `null` | R3, R6 | derived | fixture `senador-999999999` |
| `160000` | getMatter | `Matter(160000, inProgress: true)` | R4, R7 | derived | fixture `materia-160000` |
| `150000` | getMatter | `Matter(150000, inProgress: false)` | R4, R7 | derived | fixture `materia-150000` |
| `999999999` | getMatter | `null` | R4, R7 | derived | fixture `materia-999999999` |

## Pontos em aberto

1. O fixture `senadores-atual-recorte` guarda 2 dos 81 senadores em exercício (um com e-mail, um sem).
