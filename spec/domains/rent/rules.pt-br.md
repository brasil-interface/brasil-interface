# Aluguel (`rent`)

> Catálogo (gerado, não editar): família `payments` · `rent.adjust` (official, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Aplica ao aluguel a variação acumulada de um índice, mês a mês, pelo método da Calculadora do Cidadão do Banco Central. O índice é o do contrato. A biblioteca não guarda índices: quem chama passa as variações mensais, por exemplo as de `bcbSgs.ipca` (IPCA, série 433) ou as de `bcbSgs.getSeries` com a série 28655 (IGP-M, a que a Calculadora do Cidadão usa). Entram os meses do período, do primeiro ao último: num reajuste anual, os 12 meses desde o último reajuste.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `bcb-calculadora-metodologia` | BCB, Calculadora do Cidadão, metodologia dos índices de preços | 1 | Metodologia; exemplos 1 e 2 | read | Produto das variações mensais; série do IGP-M |
| `lei-10192-2001` | Lei 10.192/2001 | 1 | art. 2 | read | Reajuste mais de uma vez por ano é nulo |
| `lei-8245-1991` | Lei 8.245/1991 (Lei do Inquilinato) | 1 | art. 17, 18, 85 | read | As partes escolhem o índice; salário mínimo e câmbio são vedados |
| `lei-10406-2002` | Lei 10.406/2002 (Código Civil) | 1 | art. 389, parágrafo único | read | IPCA quando nenhum índice foi combinado |
| `bcb-sgs-28655` | BCB SGS, série 28655 | 1 | 12/2024 a 11/2026 | read | IGP-M mensal, dos exemplos |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `rent.adjust` | convert | `(amount: decimal, monthlyRates: list<decimal>) -> record<RentAdjustment>` com `RentAdjustment = { amount: decimal, factor: decimal }` | nenhuma | `invalid_input`, `invalid_argument`, `out_of_range` |

## Normalização

`amount` segue C-NORM-1, C-NORM-2 (aparar), C-NORM-4 e C-NORM-8, como em `currency.format`. Os itens de `monthlyRates` não são aparados.

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `rent.R1` | `amount` é o aluguel de hoje em reais, na forma que `currency.format` aceita: dígitos ASCII e, se houver, um ponto e uma ou duas casas. Outro valor gera `invalid_input` | adjust | `currency.format`, C-NORM-8 | convention | n/a |
| `rent.R2` | `monthlyRates` lista a variação de cada mês em porcento, como a API do SGS escreve: um `-` se for negativa, de 1 a 3 dígitos e, se houver, um ponto e de 1 a 10 casas (`0.52`, `-0.4881646067`). Cada uma é maior que -100. Um valor que não é lista, ou um item errado, gera `invalid_argument` | adjust | DEC-407 | convention | n/a |
| `rent.R3` | A lista tem pelo menos 12 meses: reajuste com periodicidade menor que um ano é nulo. O teto de 600 meses é nosso (DEC-407). Fora disso, gera `invalid_argument` | adjust | `lei-10192-2001` art. 2 § 1 | official | read |
| `rent.R4` | O fator acumulado é o produto de `1 + variação / 100` de todos os meses, o primeiro e o último incluídos. O produto é exato, sem arredondar no meio | adjust | `bcb-calculadora-metodologia` Metodologia | official | read |
| `rent.R5` | `factor` é o produto arredondado para 8 casas, com a metade para cima | adjust | DEC-407 | convention | n/a |
| `rent.R6` | `amount` do resultado é o aluguel vezes `factor`, arredondado para 2 casas, com a metade para cima | adjust | DEC-407 | convention | n/a |
| `rent.R7` | Um fator menor que 1 baixa o aluguel. A função não aplica piso: a cláusula que impede a queda é do contrato, e quem chama compara os valores | adjust | DEC-408 | convention | n/a |
| `rent.R8` | Aluguel, de hoje ou reajustado, de R$ 1.000.000.000.000,00 em diante gera `out_of_range` | adjust | `currency.convertToWords` | convention | n/a |

Exemplo de R4 e R5. A Calculadora do Cidadão dá 1,0929994 para o IPCA de 01/2003 a 12/2003. O produto exato é 1,092999493…: a página corta na sétima casa e aqui `factor` é `1.09299949`.

## Casos de borda

- Contrato sem índice combinado: a lei manda usar o IPCA na atualização de dívida (`lei-10406-2002`, art. 389, parágrafo único). Se isso vale para o reajuste de um contrato é questão de direito; a função não decide.
- Salário mínimo, câmbio e moeda estrangeira: não podem reajustar aluguel (`lei-8245-1991`, art. 17 e 85). A função só vê números e não percebe.
- Mês sem índice publicado: `bcbSgs` devolve menos pontos. Confira se a lista tem o número de meses do período.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
|---|---|---|---|---|
| `"1000.00", ["2.25", "1.57", "1.23", "0.97", "0.61", "-0.15", "0.20", "0.34", "0.78", "0.29", "0.34", "0.52"]` | adjust | `{"amount": "1093.00", "factor": "1.09299949"}` | R4, R6 | derived |
| `"2500.00", ["0.52", "0.16", "1.31", "0.56", "0.43", "0.26", "0.24", "0.26", "-0.11", "0.48", "0.09", "0.18"]` | adjust | `{"amount": "2611.55", "factor": "1.04461836"}` | R4, R6 | derived |
| `"2500.00", ["0.9355546153", "0.2682950862", "1.0608981699", "-0.3363784843", "0.2368053764", "-0.4881646067", "-1.6677194047", "-0.7663587800", "0.3568734454", "0.4159580961", "-0.3606222124", "0.2681883748"]` | adjust | `{"amount": "2497.29", "factor": "0.99891526"}` | R4, R7 | derived |
| `"1000.00", ["0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00"]` | adjust | `invalid_argument` | R3 | convention |

## Pontos em aberto

1. **Arredondamento (DEC-407).** Nenhuma fonte lida diz como arredondar o aluguel nem quantas casas tem o fator.
2. **Função que busca o índice.** Juntar a busca e a conta poria rede no pacote principal, o que a regra do projeto veda. Uma versão no pacote `apis` pode vir depois.
