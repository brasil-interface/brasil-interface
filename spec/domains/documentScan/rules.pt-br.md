# Busca de documentos em texto (`documentScan`)

> Catálogo (gerado, não editar): família `words-and-text` · `documentScan.find` (convention), `documentScan.mask` (official, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Um log, um arquivo de teste ou uma mensagem pode trazer o CPF ou o CNPJ de alguém. `find` diz onde estão e `mask` devolve o texto com eles cobertos. Só conta o que tem a forma do documento e os dígitos verificadores certos. A busca erra para os dois lados: um número qualquer de 11 dígitos tem cerca de 1 chance em 100 de passar como CPF, e um documento escrito em outra forma não aparece. Use como ajuda, não como prova de que o texto está limpo.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `lei-15321-2025` | Lei 15.321/2025 (LDO 2026) | 1 | art. 163 | read | Máscara do CPF em dado publicado, a mesma de `cpf.R8`. Não há máscara oficial de CNPJ |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `documentScan.find` | convert | `(text: string) -> list<record<DocumentMatch>>` com `DocumentMatch = { type: string, value: string, start: int, end: int }` | nenhuma | `invalid_input` |
| `documentScan.mask` | convert | `(text: string) -> string` | nenhuma | `invalid_input` |

## Normalização

O texto não é aparado nem mudado antes da busca. Vale C-NORM-1. O teto de C-NORM-8 dá lugar ao de R1.

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `documentScan.R1` | O texto tem até 1.000.000 de pontos de código. Mais que isso, ou um valor que não é texto, gera `invalid_input`. Texto vazio é aceito | find, mask | C-NORM-1, C-NORM-8, DEC-402 | convention | n/a |
| `documentScan.R2` | Um candidato a CPF são 11 dígitos ASCII, com ou sem cada separador da máscara `000.000.000-00` no seu lugar. Nenhum outro caractere cabe no meio, nem espaço | find, mask | `cpf.format`, DEC-402 | convention | n/a |
| `documentScan.R3` | Um candidato a CNPJ são 12 letras ou dígitos ASCII e 2 dígitos ASCII, com ou sem cada separador da máscara `AA.AAA.AAA/AAAA-DD` no seu lugar. Letra minúscula vale como maiúscula | find, mask | `cnpj.format`, C-NORM-5, DEC-402 | convention | n/a |
| `documentScan.R4` | O candidato não pode ter letra ou dígito ASCII logo antes nem logo depois. Qualquer outro caractere, ou o começo ou o fim do texto, serve de borda | find, mask | DEC-402 | convention | n/a |
| `documentScan.R5` | O candidato conta quando `cpf.isValid` ou `cnpj.isValid` o aceita. Um CNPJ só de zeros não conta | find, mask | `cpf.isValid`, `cnpj.isValid`, DEC-402 | convention | n/a |
| `documentScan.R6` | A busca vai da esquerda para a direita e testa CNPJ antes de CPF em cada posição. Depois de um achado ela segue do fim dele. Depois de um candidato recusado ela segue da posição seguinte ao começo dele | find, mask | DEC-402 | convention | n/a |
| `documentScan.R7` | `find` devolve os achados na ordem do texto: `type` é `cpf` ou `cnpj`; `value` é a forma canônica; `start` e `end` são posições em pontos de código, contadas de zero, e `end` é a posição logo depois do último caractere. Sem achado, a lista é vazia | find | C-NORM-6, C-NORM-8 | convention | n/a |
| `documentScan.R8` | `mask` troca cada CPF por `***.ddd.ddd-**`, com as posições 4 a 9 à vista, como `cpf.R8`, mesmo que ele esteja escrito sem máscara | mask | `lei-15321-2025` art. 163 | official | read |
| `documentScan.R9` | `mask` troca cada CNPJ por `**.***.***/****-**`, sem nenhum caractere à vista | mask | DEC-403 | convention | n/a |
| `documentScan.R10` | O resto do texto volta igual. O que `mask` escreve não é candidato, então aplicar `mask` de novo não muda nada | mask | DEC-402 | convention | n/a |

## Casos de borda

- CPF com espaços entre os grupos: não é achado (R2).
- CPF dentro de um número maior, como uma chave de NF-e: não é achado (R4).
- CPF em uma URL ou depois de `_`: é achado (R4).
- Emoji antes do documento: conta como um ponto de código (R7). Em Java, C#, JavaScript e Dart a posição nativa da string pode ser outra.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
|---|---|---|---|---|
| `"cpf 172.868.097-25, tel. 11 91234-5678"` | find | `[{"type": "cpf", "value": "17286809725", "start": 4, "end": 18}]` | R2, R7 | convention |
| `"cpf=17286809725&x=1"` | find | `[{"type": "cpf", "value": "17286809725", "start": 4, "end": 15}]` | R2 | convention |
| `"CNPJ 47.300.005/0001-01."` | find | `[{"type": "cnpj", "value": "47300005000101", "start": 5, "end": 23}]` | R3 | convention |
| `"12.ABC.345/01DE-35"` | find | `[{"type": "cnpj", "value": "12ABC34501DE35", "start": 0, "end": 18}]` | R3 | convention |
| `"172868097-25 47300005/0001-01"` | find | `[{"type": "cpf", "value": "17286809725", "start": 0, "end": 12}, {"type": "cnpj", "value": "47300005000101", "start": 13, "end": 29}]` | R2, R3, R7 | convention |
| `"47.300.005/0001-01 172.868.097-25 17286809725"` | find | `[{"type": "cnpj", "value": "47300005000101", "start": 0, "end": 18}, {"type": "cpf", "value": "17286809725", "start": 19, "end": 33}, {"type": "cpf", "value": "17286809725", "start": 34, "end": 45}]` | R7 | convention |
| `"😀 ação 17286809725"` | find | `[{"type": "cpf", "value": "17286809725", "start": 7, "end": 18}]` | R7 | convention |
| `"172.868.097-26"` | find | `[]` | R5 | convention |
| `"111.111.111-11 00000000000 00000000000000 00.000.000/0000-00"` | find | `[]` | R5 | convention |
| `"172868097251"` | find | `[]` | R4 | convention |
| `"/users/17286809725/"` | find | `[{"type": "cpf", "value": "17286809725", "start": 7, "end": 18}]` | R4 | convention |
| `"172 868 097 25"` | find | `[]` | R2 | convention |
| `"35260747300005000101550010000000011000000013"` | find | `[]` | R4 | convention |
| `"cpf 172.868.097-25, tel. 11 91234-5678"` | mask | `"cpf ***.868.097-**, tel. 11 91234-5678"` | R8 | derived |
| `"17286809725"` | mask | `"***.868.097-**"` | R8 | derived |
| `"CNPJ 47.300.005/0001-01."` | mask | `"CNPJ **.***.***/****-**."` | R9 | convention |
| `"172.868.097-26"` | mask | `"172.868.097-26"` | R5 | convention |
| `"***.868.097-** **.***.***/****-**"` | mask | `"***.868.097-** **.***.***/****-**"` | R10 | convention |

## Pontos em aberto

1. **Máscara do CNPJ (DEC-403).** Nenhuma fonte define uma. A escolha é cobrir tudo.
2. **CPF com espaços.** Aceitar `172 868 097 25` acharia mais, e também confundiria mais telefones e valores em colunas.
