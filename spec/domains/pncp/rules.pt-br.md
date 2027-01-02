# PNCP (`pncp`)

> Catálogo (gerado, não editar): família `apis` · `pncp.listTenders` (consensus, unconfirmed), `pncp.getOrgan` (consensus, unconfirmed)

## O que é

O Portal Nacional de Contratações Públicas (PNCP) publica contratações (editais/avisos) e órgãos públicos federais, estaduais e municipais em uma API pública sem chave (DEC-550). Este domínio expõe apenas contratações por data de publicação e consulta de órgão por CNPJ: contratos, atas, resultados/adjudicações, fornecedores e CPFs ficam deliberadamente fora do escopo (DEC-551). A descoberta dos endpoints usou `github.com/Mcp-Brasil/mcp-brasil` (MIT) apenas como referência, sem cópia de código.

## Fontes

| Id | Fonte | Nível | Localizador | Status | Notas |
|---|---|---|---|---|---|
| `pncp-consulta-openapi` | PNCP Consulta API OpenAPI 3.0 specification | 1 | https://pncp.gov.br/api/consulta/v3/api-docs | read | Salvo em `spec/evidence/pncp-consulta-openapi.json` em 2026-12-30. |
| `pncp-pncp-openapi` | PNCP Core API OpenAPI 3.0 specification | 1 | https://pncp.gov.br/api/pncp/v3/api-docs | read | Salvo em `spec/evidence/pncp-pncp-openapi.json` em 2026-12-30. |
| `pncp-api-live` | Respostas ao vivo da API do PNCP | 1 | https://pncp.gov.br/api/ | read | Verificado em 2026-12-30; recortes sintéticos/anonimizados estão em `spec/domains/pncp/fixtures/`. |
| `mcp-brasil-pncp` | Mcp-Brasil/mcp-brasil (MIT) | 2 | https://github.com/Mcp-Brasil/mcp-brasil | cited | Referência apenas para descoberta de endpoints; nenhum código copiado. |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `pncp.listTenders` | network (`apis`) | `(query: record<TenderQuery>) -> record<TenderPage>`, com `TenderQuery = { startDate: date, endDate: date, modality: int, page: optional<int> }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `pncp.getOrgan` | network (`apis`) | `(cnpj: string) -> optional<record<Organ>>` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `invalid_input`, `network`, `timeout`, `rate_limited`, `upstream` |

## Regras

| Id | Regra | Aplica-se a | Fonte | Proveniência | Status |
|---|---|---|---|---|---|
| `pncp.R1` | Os clientes acessam a API pública do PNCP em `{baseUrl}` (padrão `https://pncp.gov.br`), sem chave. A descoberta dos endpoints usou `github.com/Mcp-Brasil/mcp-brasil` (MIT) como referência, sem cópia de código; URLs, parâmetros e campos foram verificados nas especificações OpenAPI oficiais e na API ao vivo (DEC-550). Contratos, adjudicações, fornecedores, CPF, `usuarioNome` e URLs de origem/processo ficam fora do escopo (DEC-551). | listTenders, getOrgan | `pncp-consulta-openapi`, `pncp-pncp-openapi`, `mcp-brasil-pncp` | official | read |
| `pncp.R2` | `query` de `listTenders` é um objeto com apenas `startDate`, `endDate`, `modality` e `page` opcional; objeto inválido ou chave desconhecida gera `invalid_argument`. Campos obrigatórios ausentes ou com tipo errado (`startDate`/`endDate` não texto, `modality` não inteiro ou booleano, `page` presente e não inteiro/booleano) geram `invalid_argument` com o nome do campo. `startDate` e `endDate` são datas ISO (`YYYY-MM-DD`, C-SIG-10); texto que não é data real gera `invalid_input` (campo `startDate` ou `endDate`). `startDate > endDate` gera `invalid_argument` (campo `endDate`). `modality` deve ser inteiro entre 1 e 9999; fora disso gera `invalid_argument` (campo `modality`). `page` ausente ou nulo vale `1`; deve ser inteiro entre 1 e `2^53 - 1`, senão `invalid_argument` (campo `page`) (DEC-552). | listTenders | `pncp-consulta-openapi`, `pncp-api-live` | consensus | unconfirmed |
| `pncp.R3` | `listTenders` faz um GET a `{baseUrl}/api/consulta/v1/contratacoes/publicacao` com query `dataInicial={YYYYMMDD}&dataFinal={YYYYMMDD}&codigoModalidadeContratacao={modality}&pagina={page}&tamanhoPagina=10`. O tamanho de página 10 é o mínimo aceito pela API ao vivo (`5` retorna HTTP 400) (DEC-552). | listTenders | `pncp-consulta-openapi` (`/v1/contratacoes/publicacao`), `pncp-api-live` | official | read |
| `pncp.R4` | Na resposta de `listTenders`, HTTP 204 (corpo vazio) retorna `TenderPage { items: [], hasMore: false }` (DEC-553). HTTP 200 exige um objeto JSON com `data` (lista de contratações; lista vazia dá `items: []`). `hasMore` é `paginasRestantes > 0` quando `paginasRestantes` está presente (inteiro >= 0, não booleano); se ausente ou `null`, `numeroPagina < totalPaginas` (ambos inteiros >= 0, não booleanos); fora disso gera `upstream`. Cada item vira `Tender`: `controlNumber` (`numeroControlePNCP`), `purchaseNumber` (`numeroCompra`), `year` (`anoCompra`, inteiro >= 0), `process` (`processo`, texto opcional), `organCnpj` (`orgaoEntidade.cnpj`), `organName` (`orgaoEntidade.razaoSocial`), `unitName` (`unidadeOrgao.nomeUnidade`), `municipality` (`unidadeOrgao.municipioNome`), `uf` (`unidadeOrgao.ufSigla`), `modalityId` (`modalidadeId`, inteiro >= 0), `modalityName` (`modalidadeNome`), `status` (`situacaoCompraNome`), `description` (`objetoCompra`), `estimatedTotal` (`valorTotalEstimado`, decimal opcional: texto do número JSON sem zeros à direita na fração nem ponto final; expoente gera `upstream`) e `publishedAt` (`dataPublicacaoPncp`). Chave obrigatória ausente ou tipo errado gera `upstream`. A ordem do serviço é mantida. Campo inteiro que chega como `-0` gera `upstream`. Decimal que chega como `-0` ou `-0.0` vale `-0`. | listTenders | `pncp-consulta-openapi` (`PaginaRetornoRecuperarCompraPublicacaoDTO`), `pncp-api-live` | consensus | unconfirmed |
| `pncp.R5` | `cnpj` de `getOrgan` é um texto (C-NORM-1; outro valor ou surrogate isolado gera `invalid_input`, campo `cnpj`). Mais de 256 pontos de código antes de `trim` gera `invalid_argument` (campo `cnpj`, C-NORM-8). Tira espaços das pontas (C-NORM-2) e remove `.`, `/`, `-` e espaços ASCII (C-NORM-3). Letras minúsculas ASCII (`a`-`z`) são dobradas para maiúsculas (`A`-`Z`, C-NORM-5, DEC-13, `cnpj.R3`). Deve sobrar exatamente 14 caracteres: 12 em `0`-`9`/`A`-`Z` seguidos de 2 dígitos `0`-`9` (`cnpj.R1`, DEC-554); caracteres fora do ASCII, letras nos DVs ou outro tamanho geram `invalid_argument` (campo `cnpj`) antes de qualquer requisição. A biblioteca não verifica dígitos verificadores localmente (C-SIG-2); HTTP 400 da API gera `invalid_input`. | getOrgan | C-NORM-1..C-NORM-5, C-NORM-8, C-SIG-2, `cnpj.R1`, `cnpj.R3`, `pncp-api-live` | convention | n/a |
| `pncp.R6` | `getOrgan` faz um GET a `{baseUrl}/api/pncp/v1/orgaos/{cnpj}`. HTTP 404 retorna `none` (C-NULL-1). HTTP 400 gera `invalid_input`. HTTP 200 exige um objeto JSON convertido em `Organ`: `cnpj` (`cnpj`), `legalName` (`razaoSocial`), `tradeName` (`nomeFantasia`, texto opcional), `legalNatureCode` (`codigoNaturezaJuridica`, texto opcional), `legalNature` (`descricaoNaturezaJuridica`, texto opcional), `sphere` (`esferaId`, texto opcional), `power` (`poderId`, texto opcional), `status` (`situacaoCadastral`, texto opcional), `active` (`statusAtivo`, booleano) e `validated` (`validado`, booleano). Chave obrigatória ausente ou tipo errado gera `upstream`. | getOrgan | `pncp-pncp-openapi` (`OrgaoConsultaDTO`), `pncp-api-live` | consensus | unconfirmed |
| `pncp.R7` | Erros (C-ERR-2): falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 429 gera `rate_limited` com `retryAfter` do cabeçalho `Retry-After`; `getOrgan` retorna `none` em 404 e gera `invalid_input` em 400; `listTenders` gera `not_found` em 404; 3xx (nunca seguido, C-NET-6), 5xx, qualquer outro status fora de 2xx e corpo fora da forma geram `upstream`. | listTenders, getOrgan | C-ERR-2, C-NULL-1, C-NET-6 | convention | n/a |
| `pncp.R8` | GET tenta de novo no máximo 2 vezes, só em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). Opções (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://pncp.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). Opção desconhecida ou valor ruim gera `invalid_argument` antes de qualquer requisição. | listTenders, getOrgan | C-NET-2, C-NET-3, C-OPT-1 | convention | n/a |
| `pncp.R9` | Ordem de checagem (C-SIG-12): opções primeiro, depois o argumento (`query` em `listTenders` na ordem `startDate`, `endDate`, `modality`, `page`, e por fim `startDate <= endDate`; `cnpj` em `getOrgan`). A primeira falha decide o erro. | listTenders, getOrgan | C-SIG-12, C-OPT-1 | convention | n/a |

## Casos de borda

- Em 2026-12-30, `/consulta/v1/contratacoes/publicacao` respondeu HTTP `204 No Content` com corpo vazio tanto para datas futuras sem registros quanto para `pagina` além de `totalPaginas`.
- Em 2026-12-30, `tamanhoPagina=5` respondeu HTTP `400` (`must be greater than or equal to 10`).
- Em 2026-12-30, `dataInicial > dataFinal` respondeu HTTP `422` (`Data Inicial deve ser anterior ou igual à Data Final`).
- Em 2026-12-30, `codigoModalidadeContratacao=999` respondeu HTTP `404` (`Modalidade de contratação não encontrada.`).
- Em 2026-12-30, `/api/pncp/v1/orgaos/00000000000000` respondeu HTTP `400` (`CNPJ inválido`), `/api/pncp/v1/orgaos/12abc34501de35` respondeu HTTP `400` (minúsculas) e `/api/pncp/v1/orgaos/11222333000181` e `/api/pncp/v1/orgaos/12ABC34501DE35` responderam HTTP `404` (`Ente não cadastrado.`) (DEC-554).

## Pontos em aberto

1. Filtros opcionais de `listTenders` (`uf`, `codigoMunicipioIbge`, `cnpj`, `codigoModoDisputa`) foram deixados fora deste primeiro recorte para manter a assinatura mínima (DEC-550).
2. A verificação de dígitos verificadores do CNPJ em `getOrgan` segue C-SIG-2 e fica delegada à API do PNCP (HTTP 400 -> `invalid_input`).
