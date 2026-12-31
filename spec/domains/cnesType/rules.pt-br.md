# Tipos de unidade de saúde CNES (`cnesType`)

> Catálogo (gerado, não editar): família `tax-and-classification-tables` · `cnesType.get` (official, read), `cnesType.isValid` (official, read), `cnesType.list` (official, read)

> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Os 39 códigos de tipo de unidade de saúde do CNES (Cadastro Nacional de Estabelecimentos de Saúde), publicados pela API de Dados Abertos do Ministério da Saúde em `/cnes/tipounidades` (DEC-750). A lista contém apenas códigos e descrições de classificação, sem dados pessoais. O endpoint `/cnes/estabelecimentos` fica de fora por risco de dados pessoais em consultórios isolados (`codigo_tipo_unidade: 22`) registrados como Pessoa Física.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `ms-cnes-tipounidades` | Ministério da Saúde, API de Dados Abertos — CNES Tipos de Unidade | 1 | `/cnes/tipounidades` (`tipos_unidade`, 39 registros) | read | Obtida em 2026-12-30. Dados públicos abertos (LAI Lei 12.527/2011, Decreto 8.777/2016). Sem licença declarada na resposta |

Dados: nenhuma licença declarada na resposta da API (DEC-133, DEC-750). dataVersion: `2026-12-30`, data da cópia (DEC-132). Crédito ao Ministério da Saúde no `NOTICE` raiz.

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `cnesType.isValid` | predicate | `(value: string) -> bool` | nenhuma | nenhum (retorna `false`) |
| `cnesType.get` | lookup | `(value: string) -> record or none` | nenhuma | nenhum (C-NULL-1) |
| `cnesType.list` | list | `() -> list<record>` | nenhuma | nenhum |

Um registro `CnesTypeInfo` é `{code, description}`: o código canônico de dois dígitos ASCII com zero à esquerda (`"01"` a `"85"`) e a descrição verbatim de `descricao_tipo_unidade`.

## Normalização

- Aplicam-se C-NORM-1, C-NORM-2, C-NORM-4, C-NORM-7 e C-NORM-8.
- Separadores (C-NORM-3): nenhum. Espaços apenas no começo e no fim são removidos (C-NORM-2).
- Preenchimento (C-NORM-7, DEC-750): valores de 1 dígito ASCII recebem um zero à esquerda para formar 2 dígitos (`"1"` -> `"01"`, `"7"` -> `"07"`), alinhando o inteiro `codigo_tipo_unidade` da API à exibição CNES de 2 dígitos.
- Forma canônica: dois dígitos ASCII, por exemplo `"01"`, `"22"`, `"73"`.
- Máscara de exibição: nenhuma. Não há `format`.

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `cnesType.R1` | Após rejeitar não-texto (C-NORM-1), rejeitar entradas com mais de 256 pontos de código antes do trim (C-NORM-8) e remover espaços do começo e do fim (C-NORM-2), um código de tipo de unidade CNES tem 1 ou 2 dígitos ASCII (C-NORM-4). Um valor de 1 dígito recebe um zero à esquerda para 2 dígitos (ex.: `"1"` -> `"01"`; DEC-750) | get, isValid | `ms-cnes-tipounidades`, `tipos_unidade[].codigo_tipo_unidade` | official | read |
| `cnesType.R2` | Um valor é válido quando, depois de R1, é um dos 39 códigos de dois dígitos da tabela `data.cnesType` (`spec/data/cnesType.json`), de `"01"` a `"85"` (DEC-750) | get, isValid, list | `ms-cnes-tipounidades`, `/cnes/tipounidades` (39 registros) | official | read |
| `cnesType.R3` | `get` devolve `{code, description}` com o código canônico de 2 dígitos e a descrição verbatim de `descricao_tipo_unidade`. Devolve `none` quando R1 ou R2 não valem (C-NULL-1) | get | `ms-cnes-tipounidades`, `tipos_unidade[].descricao_tipo_unidade` | convention | n/a |
| `cnesType.R4` | `list()` devolve os 39 registros `CnesTypeInfo` da tabela `data.cnesType` em ordem crescente de `code` (`"01"` a `"85"`). Nunca devolve lista vazia (C-NULL-2) | list | `ms-cnes-tipounidades`, `/cnes/tipounidades` (39 registros) | convention | n/a |

## Casos de borda

- `""` e `"   "`: `isValid` é `false`; `get` devolve `none`.
- `"1"` e `"01"`: ambos válidos; `get` devolve `{code: "01", description: "POSTO DE SAUDE"}`.
- `" 73 "`: válido após trim; `get` devolve `{code: "73", description: "PRONTO ATENDIMENTO"}`.
- `"00"`, `"03"`, `"99"` e `"3"`: `isValid` é `false`; `get` devolve `none`.
- `"0 1"`, `"001"` e `"1a"`: `isValid` é `false`; `get` devolve `none`.
- `"０１"` e `"٠١"` (dígitos não-ASCII): `isValid` é `false`; `get` devolve `none`.
- Mais de 256 pontos de código antes do trim: `isValid` é `false`; `get` devolve `none`.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de fonte do caso | Fonte |
|---|---|---|---|---|---|
| `01` | isValid | true | R1, R2 | official | `ms-cnes-tipounidades`, `codigo_tipo_unidade: 1` |
| `7` | get | `{code: "07", description: "HOSPITAL ESPECIALIZADO"}` | R1, R2, R3 | official | `ms-cnes-tipounidades`, `codigo_tipo_unidade: 7` |
| `03` | isValid | false | R2 | derived | não está na tabela |
| `(sem args)` | list | 39 registros, `"01"` a `"85"` | R2, R4 | official | `ms-cnes-tipounidades`, `/cnes/tipounidades` |

## Pontos em aberto

1. **Retrato.** A tabela é um retrato de 2026-12-30. Códigos adicionados ou alterados depois pelo Ministério da Saúde não estão refletidos.
2. **Licença.** A resposta da API não declara licença explícita; os dados são tratados como dados abertos federais com crédito no `NOTICE` raiz (DEC-750).
