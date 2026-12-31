# TCE-SP (`tceSp`)

> Catálogo (gerado, não editar): família `apis` · `tceSp.listMunicipalities` (consensus, cited), `tceSp.listRevenues` (consensus, cited)

## O que é

A API de Transparência do Tribunal de Contas do Estado de São Paulo (TCE-SP) publica a lista de municípios fiscalizados pelo tribunal e suas receitas mensais, sem chave de acesso (DEC-680 a DEC-684). A descoberta dos endpoints usou `github.com/Mcp-Brasil/mcp-brasil` (MIT) apenas como referência, sem cópia de código; URLs, parâmetros e campos JSON foram conferidos ao vivo em `https://transparencia.tce.sp.gov.br/api` em 2026-12-30.

Este domínio inclui apenas municípios e receitas. Despesas municipais (`despesas`) ficam fora de propósito porque misturam favorecidos `PESSOA FÍSICA` (dados pessoais) e chegam a ~2,9 MB por mês (DEC-680).

**Valores monetários:** o campo `amount` (`vl_arrecadacao`) vem no formato brasileiro (por exemplo `"3.792,38"` ou `"-2.214.853,95"`, com ponto para milhar e vírgula para decimal) e é preservado **literalmente como texto exato**, sem conversão para ponto flutuante nem alteração de separadores (DEC-681).

## Fontes

| Id | Fonte | Nível | Localizador | Status | Notas |
|---|---|---|---|---|---|
| `tce-sp-api-live` | API Transparência TCE-SP (respostas ao vivo) | 1 | `https://transparencia.tce.sp.gov.br/api` | read | Verificado ao vivo em 2026-12-30: `/api/json/municipios` (644 municípios, sem a capital São Paulo) e `/api/json/receitas/{municipio}/{ano}/{mes}`. |
| `mcp-brasil-tce-sp` | `Mcp-Brasil/mcp-brasil` (MIT) | 2 | `https://github.com/Mcp-Brasil/mcp-brasil` | cited | Referência apenas para descoberta dos endpoints; nenhum código foi copiado. |

Todas as fixtures em `fixtures/` são sintéticas e inventadas, sem dados pessoais de cidadãos.

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `tceSp.listMunicipalities` | network (`apis`) | `(options?) -> list<TceSpMunicipality>`, com `TceSpMunicipality = { slug: string, name: string }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |
| `tceSp.listRevenues` | network (`apis`) | `(query: record<RevenueQuery>, options?) -> list<Revenue>`, com `RevenueQuery = { municipality: string, year: int, month: int }` e `Revenue = { agency: string, month: string, source: string, application: string, heading: string, subheading: string, amount: string }` | `baseUrl`, `timeout`, `userAgent` (C-NET-2) | `invalid_argument`, `network`, `timeout`, `not_found`, `rate_limited`, `upstream` |

## Normalização

- `query.municipality`: texto com até 256 pontos de código antes do corte (C-NORM-8), aparado nas pontas (C-NORM-2), letras ASCII em minúsculas, aceitando apenas `^[a-z0-9]+(-[a-z0-9]+)*$`.
- `query.year`: inteiro entre `2014` e `2100` inclusive.
- `query.month`: inteiro entre `1` e `12` inclusive.
- Todos os textos retornados pela API (incluindo `amount` em formato brasileiro como `"3.792,38"`, `subheading` vazio `""` e eventuais entidades HTML como `&quot;`) são mantidos literalmente como enviados (DEC-681, DEC-684).

## Regras

| Id | Regra | Funções | Fonte | Proveniência | Status |
|---|---|---|---|---|---|
| `tceSp.R1` | Os clientes chamam a API pública do TCE-SP em `{baseUrl}/api/json` (padrão `https://transparencia.tce.sp.gov.br`), sem chave: `listMunicipalities` faz `GET {baseUrl}/api/json/municipios` e `listRevenues` faz `GET {baseUrl}/api/json/receitas/{municipality}/{year}/{month}`. Despesas municipais ficam de fora porque misturam favorecidos `PESSOA FÍSICA` (dados pessoais) e chegam a ~2,9 MB por mês (DEC-680). Descoberta de endpoints via `github.com/Mcp-Brasil/mcp-brasil` (MIT), sem cópia de código. | listMunicipalities, listRevenues | `tce-sp-api-live`; `mcp-brasil-tce-sp` | consensus | cited |
| `tceSp.R2` | `query` de `listRevenues` é um objeto `RevenueQuery` com exatamente `municipality`, `year` e `month`. Não ser objeto, campo ausente/nulo ou tipo errado gera `invalid_argument` (`tceSp.R2`); chave desconhecida gera `invalid_argument` (`C-OPT-1`). Os campos são checados na ordem declarada (DEC-366, DEC-682): `municipality` (texto com até 256 pontos de código antes de aparar, aparado e convertido para minúsculas ASCII, casando `^[a-z0-9]+(-[a-z0-9]+)*$`, evitando injeção de caminho), `year` (inteiro de `2014` a `2100`) e `month` (inteiro de `1` a `12`). Qualquer falha ocorre antes da requisição (DEC-683). | listRevenues | C-NORM-2, C-NORM-8, C-OPT-1, DEC-366, DEC-682, DEC-683 | convention | n/a |
| `tceSp.R3` | `listMunicipalities` espera uma lista JSON de objetos `{municipio, municipio_extenso}` (ambos textos) e mapeia para `TceSpMunicipality {slug, name}`. A lista é ordenada em ordem crescente de `slug` (C-NULL-2, DEC-684). | listMunicipalities | `tce-sp-api-live` (`/api/json/municipios`, 2026-12-30); C-NULL-2 | consensus | cited |
| `tceSp.R4` | `listRevenues` espera uma lista JSON de objetos `{orgao, mes, ds_fonte_recurso, ds_cd_aplicacao_fixo, ds_alinea, ds_subalinea, vl_arrecadacao}` (todos textos) e mapeia para `Revenue {agency, month, source, application, heading, subheading, amount}`. Mantém a ordem do servidor e preserva todos os textos literalmente, inclusive `ds_subalinea` vazio (`""`), entidades HTML (`&quot;`) e o valor monetário `amount` **exatamente no formato brasileiro** (ex.: `"3.792,38"`, `"-2.214.853,95"`), sem conversão numérica (DEC-681, DEC-684). | listRevenues | `tce-sp-api-live` (`/api/json/receitas/...`, 2026-12-30); DEC-681, DEC-684 | consensus | cited |
| `tceSp.R5` | Lista vazia `[]` retorna lista vazia (C-NULL-2). Na API ao vivo, municípios fora da jurisdição do TCE-SP (como `sao-paulo`, fiscalizado pelo TCM-SP) ou períodos sem receita publicada devolvem HTTP 200 com `[]`. | listMunicipalities, listRevenues | `tce-sp-api-live` (2026-12-30); C-NULL-2 | consensus | cited |
| `tceSp.R6` | Erros (C-ERR-2): falha de conexão ou DNS gera `network`; tempo esgotado gera `timeout`; 404 gera `not_found`; 429 gera `rate_limited` com `retryAfter` de `Retry-After` (segundos ou data HTTP); 5xx, 400, 3xx (sem seguir redirecionamento, C-NET-6) e corpo fora da forma de R3/R4 (JSON inválido, não lista, campo ausente ou não texto) geram `upstream`. | listMunicipalities, listRevenues | C-ERR-2, C-NET-6 | convention | n/a |
| `tceSp.R7` | GET tenta de novo no máximo 2 vezes, apenas em `network`, `timeout`, 502, 503 e 504, esperando 1 s e depois 2 s (C-NET-3). | listMunicipalities, listRevenues | C-NET-3 | convention | n/a |
| `tceSp.R8` | Opções de cliente (C-NET-2, C-OPT-1): `baseUrl` (padrão `https://transparencia.tce.sp.gov.br`), `timeout` (padrão 10 s) e `userAgent` (padrão `brasil-interface/<version>`). As opções são checadas antes de `query` (C-SIG-12). Opção desconhecida ou inválida gera `invalid_argument` antes de qualquer requisição. | listMunicipalities, listRevenues | C-NET-2, C-OPT-1, C-SIG-12 | convention | n/a |

## Casos de borda

- A capital `sao-paulo` não consta em `/api/json/municipios` (é fiscalizada pelo TCM-SP); consultar receitas de `sao-paulo` retorna `[]` (R5).
- A API ao vivo devolveu HTTP 200 com `[]` para `municipio-inexistente`, meses `0` e `13`, e anos `2013` e `2099`; por isso `tceSp.R2` valida esses argumentos localmente antes da chamada.
- A API ao vivo retornou HTTP 429 em rajadas de requisições; `tceSp.R6` mapeia para `rate_limited` com `retryAfter`.
- Em 2014, `ds_subalinea` aparece preenchido; em 2024 e 2025, frequentemente vem como `""`.
- Valores em `vl_arrecadacao` podem ser negativos (ex.: deduções do FUNDEB como `"-2.214.853,95"`).

## Pontos em aberto

- Despesas municipais (`despesas`) não serão incluídas enquanto misturarem dados pessoais de `PESSOA FÍSICA`.
