# TCU (`tcu`)

> Catálogo (gerado, não editar): família `apis` · `tcu.listRulings` (consensus, read), `tcu.listDebarredCompanies` (consensus, read)

## O que é

Cliente de rede (`apis`, sem chave) para dados públicos do Tribunal de Contas da União (TCU): acórdãos (`listRulings`) e licitantes jurídicos declarados inidôneos (`listDebarredCompanies`). Referência de descoberta de endpoints: `github.com/Mcp-Brasil/mcp-brasil` (MIT), sem cópia de código; URLs e campos verificados diretamente na documentação e nos endpoints oficiais do TCU (DEC-540, DEC-541).

## Fontes

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `tcu-webservices-docs` | Webservices TCU — Portal de Dados Abertos | 1 | https://sites.tcu.gov.br/dados-abertos/webservices-tcu/ | read | Documentação oficial de `acordao/recupera-acordaos` (GET) e `publico/responsaveis-inidoneos` (POST). Lida em 2026-12-29. |
| `tcu-dados-abertos-acordaos` | TCU Dados Abertos — recupera-acordaos API | 1 | https://dados-abertos.apps.tcu.gov.br/api/acordao/recupera-acordaos | read | Amostra ao vivo em 2026-12-29 (20 linhas). Diferenças em relação à doc: `urlArquivoPdf` (não `urlArquivoPDF`) e presença de `numeroAta`. |
| `tcu-certidoes-inidoneos` | TCU Certidões — responsaveis-inidoneos API | 1 | https://certidoes.apps.tcu.gov.br/api/publico/responsaveis-inidoneos | read | Checagem POST ao vivo em 2026-12-29 (120 linhas: 119 CNPJ, 1 CPF; GET retorna 405). `numeroRegistro`, `municipio` e `uf` podem ser `null`. |
| `mcp-brasil-tcu` | Mcp-Brasil/mcp-brasil (MIT) — TCU endpoint discovery reference | 2 | https://github.com/Mcp-Brasil/mcp-brasil | read | Apenas referência para descoberta de endpoints; nenhum código copiado. |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `tcu.listRulings` | network (`apis`) | `(offset: int, limit: int, options?) -> list<Ruling>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `tcu.listDebarredCompanies` | network (`apis`) | `(options?) -> list<DebarredCompany>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `tcu.R1` | `offset` é um inteiro (outro tipo, booleano incluído, gera `invalid_input`, campo `offset`). Menor que 0 ou maior que 2^53 - 1 (9007199254740991) gera `invalid_argument` (campo `offset`). | listRulings | C-ERR-2, DEC-541 | convention | n/a |
| `tcu.R2` | `limit` é um inteiro (outro tipo, booleano incluído, gera `invalid_input`, campo `limit`). Fora de 1 a 100 gera `invalid_argument` (campo `limit`, DEC-541). | listRulings | C-ERR-2, DEC-541 | convention | n/a |
| `tcu.R3` | `listRulings` faz um GET a `{baseUrl}/api/acordao/recupera-acordaos?inicio={offset}&quantidade={limit}`. A resposta de sucesso é uma lista JSON. Cada item vira `Ruling`: `key` (`key`), `type` (`tipo`), `year` (`anoAcordao`), `title` (`titulo`), `number` (`numeroAcordao`), `minutesNumber` (`numeroAta`, texto ou none), `panel` (`colegiado`), `sessionDate` (`dataSessao`, `DD/MM/AAAA` convertido para data ISO `AAAA-MM-DD`, C-SIG-10), `rapporteur` (`relator`), `status` (`situacao`), `summary` (`sumario`, texto ou none), `file` (`urlArquivo`, texto ou none), `pdf` (`urlArquivoPdf`, texto ou none; na resposta ao vivo é `Pdf`, não `PDF`, DEC-541) e `link` (`urlAcordao`, texto ou none). Campo ausente, tipo errado ou data inexistente gera `upstream`. | listRulings | `tcu-webservices-docs` (Consultar Acórdãos); `tcu-dados-abertos-acordaos` (live sample 2026-12-29) | consensus | read |
| `tcu.R4` | A lista de `listRulings` mantém a ordem do serviço. Uma lista vazia (`[]`) retorna `[]` (C-NULL-2). | listRulings | C-NULL-2 | convention | n/a |
| `tcu.R5` | Em `listRulings`: GET tenta de novo no máximo 2 vezes, só em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://dados-abertos.apps.tcu.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). 429 gera `rate_limited` com `retryAfter`; 404 gera `not_found`; 3xx (C-NET-6), 400, 5xx e corpo inválido geram `upstream`. | listRulings | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `tcu.R6` | `listDebarredCompanies` faz um POST a `{baseUrl}/api/publico/responsaveis-inidoneos` com corpo JSON `{}` e cabeçalho `Content-Type: application/json`, sem nova tentativa (C-NET-3, DEC-540). Os endpoints GET antigos (`/api/licitantes-inidoneos/recupera-licitantes-inidoneos` e `/ords/condenacao/consulta/inidoneos`) responderam HTTP 404 em 2026-12-29. | listDebarredCompanies | `tcu-webservices-docs` (Webservice REST para Licitantes Inidôneos); `tcu-certidoes-inidoneos` (live POST check 2026-12-29); `mcp-brasil-tcu` (reference) | consensus | read |
| `tcu.R7` | A resposta de sucesso de `listDebarredCompanies` é uma lista JSON. Cada item deve ter `tipoRegistro` como texto. Para não expor dados de pessoa física (DEC-540), apenas itens com `tipoRegistro == "CNPJ"` são retornados, na ordem do serviço; outros tipos são descartados. Cada item CNPJ vira `DebarredCompany`: `caseNumber` (`numeroProcessoFormatado`), `name` (`nome`), `cnpj` (`numeroRegistro`, texto ou none), `municipality` (`municipio`, texto ou none), `state` (`uf`, texto ou none), `rulingNumber` (`numeroAcordaoFormatado`), `rulingDate` (`dataAcordao`, ISO), `finalJudgmentDate` (`dataTransitoEmJulgado`, ISO), `sanctionEndDate` (`dataFinalSancao`, ISO), `deliberations` (`linkDeliberacoesProcesso`) e `tracking` (`linkAcompanhamentoProcesso`). Datas vêm em `DD/MM/AAAA` e são convertidas para `AAAA-MM-DD` (C-SIG-10). Campo ausente, tipo errado ou data inexistente gera `upstream`. | listDebarredCompanies | `tcu-webservices-docs`; `tcu-certidoes-inidoneos` (live sample 2026-12-29) | consensus | read |
| `tcu.R8` | Em `listDebarredCompanies`: POST não tenta de novo (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://certidoes.apps.tcu.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). 429 gera `rate_limited` com `retryAfter`; 404 gera `not_found`; 3xx (C-NET-6), 400, 5xx e corpo inválido geram `upstream`. | listDebarredCompanies | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `tcu.R9` | Ordem de checagem (C-SIG-12): primeiro as opções, depois `offset`, depois `limit`. A primeira falha decide o erro. | listRulings | C-SIG-12 | convention | n/a |

## Casos de borda

- Os endpoints GET antigos (`/api/licitantes-inidoneos/recupera-licitantes-inidoneos` e `/ords/condenacao/consulta/inidoneos`) retornam 404.
- `GET` em `/api/publico/responsaveis-inidoneos` retorna 405; o método oficial é `POST`.
- `listDebarredCompanies` descarta linhas não-CNPJ para evitar dados pessoais (CPF / pessoa física).
- O fixture de inidôneos usa exclusivamente dados sintéticos (nenhum CPF ou nome real de pessoa física).

## Exemplos

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `0, 1` | listRulings | lista com 1 acórdão (`ACORDAO-COMPLETO-0000001`) | R3, R4 | derived | fixture `acordaos-recorte` |
| `999999, 1` | listRulings | `[]` | R4 | derived | fixture `acordaos-vazio` |
| `-1, 10` | listRulings | error `invalid_argument` | R1 | convention | no request |
| `0, 0` | listRulings | error `invalid_argument` | R2 | convention | no request |
| `0, 101` | listRulings | error `invalid_argument` | R2 | convention | no request |
| `"0", 10` | listRulings | error `invalid_input` | R1 | convention | no request |
| `0, "10"` | listRulings | error `invalid_input` | R2 | convention | no request |
| `0, 10, options {"timeout": 0}` | listRulings | error `invalid_argument` | R5 | convention | no request |
| `-1, 10, options {"timeout": 0}` | listRulings | error `invalid_argument` | R5, R9 | convention | no request |
| `0, 10, options {"mode": "strict"}` | listRulings | error `invalid_argument` | R5 | convention | no request |
| `` | listDebarredCompanies | lista com 2 empresas CNPJ (linha CPF sintética descartada) | R6, R7 | derived | fixture `inidoneos-pj-sintetico` |
| `options {"timeout": 0}` | listDebarredCompanies | error `invalid_argument` | R8 | convention | no request |
| `options {"mode": "strict"}` | listDebarredCompanies | error `invalid_argument` | R8 | convention | no request |

## Pontos em aberto

1. O endpoint de acórdãos (`dados-abertos.apps.tcu.gov.br`) aplica limitação de taxa rígida (`429 Too Many Requests` sem `Retry-After`) e pode ficar indisponível das 20h às 21h (horário de Brasília), segundo a documentação oficial.
