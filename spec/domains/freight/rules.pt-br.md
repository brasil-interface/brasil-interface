# Piso mínimo de frete (`freight`)

> Catálogo (gerado, não editar): família `transport` · `freight.calculate` (official, read)

> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

O piso mínimo de frete é o menor valor que se pode pagar, por lei, por uma viagem de caminhão de carga lotação. A ANTT publica os coeficientes; a função aplica a fórmula da Resolução 5.867/2020 à tabela vigente no dia. O pedágio não entra no piso e é pago à parte (art. 3º, § 3º); lucro, tributos e despesas de administração também ficam de fora (§ 1º).

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `antt-portaria-suroc-22-2026` | Portaria SUROC nº 22/2026 | 1 | art. 1º, 3º; Anexo, Tabelas A–D | read | Publicada em 29/09/2026, vale a partir de 30/09/2026 |
| `antt-res-6097-2026` | Resolução ANTT nº 6.097/2026 | 1 | art. 2º; Anexo, Tabelas A–D | read | Publicada em 31/12/2026, vale a partir de 07/01/2027 pela nossa contagem |
| `antt-res-5867-2020` | Resolução ANTT nº 5.867/2020, texto compilado | 1 | art. 3º a 5º | read | Com a redação da Resolução 6.076/2026 |
| `antt-como-calcular` | ANTT, página "Como calcular" | 1 | Exemplos 1 a 5; Observações | read | Exemplos com coeficientes antigos |
| `antt-calculadora-frete` | ANTT, calculadora do piso mínimo | 1 | nota 1; resultados de viagens inventadas | read | Consultada em 2026-12-30, com a Portaria 22/2026 |
| `lei-13703-2018` | Lei 13.703/2018, com a Lei 15.485/2026 | 1 | art. 5º, §§ 3º, 3º-A, 3º-B | read | Atualização até 20/01 e 20/07 |
| `lc-95-1998` | Lei Complementar 95/1998 | 1 | art. 1º, parágrafo único; art. 8º, § 1º | read | Como contar o prazo até a entrada em vigor |
| `mgi-portaria-10334-2026` | Portaria MGI nº 10.334/2026 | 1 | art. 1º, I a III | read | Dias sem expediente em Brasília em janeiro de 2027 |

## Funções

| Spec id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `freight.calculate` | convert | `(fields: record<FreightInput>) -> record<FreightResult>` | nenhuma | `invalid_input`, `invalid_argument`, `out_of_range` |

`FreightInput = { date: date, table: string, cargo: string, axles: int, distanceKm: decimal, emptyReturnKm: optional<decimal> }`

`FreightResult = { floor: decimal, ccd: decimal, cc: decimal, axles: int, act: string, validFrom: date, validUntil: date }`. `axles` é a coluna usada (R4); `act` é o ato oficial da tabela.

## Normalização

Nenhum campo é aparado (datas: C-SIG-10). As verificações seguem a ordem das regras: R1, R2, R3, R4, R5 (`table`, depois `cargo`).

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `freight.R1` | `date` é o dia da viagem, um dia que existe, `AAAA-MM-DD`. Outro valor gera `invalid_input` | calculate | C-SIG-10 | convention | n/a |
| `freight.R2` | `distanceKm` é a distância de ida, maior que zero. `emptyReturnKm` é a distância do retorno vazio, zero ou mais; sem ela vale zero. As duas têm de 1 a 6 dígitos e, se houver, ponto e 1 a 3 casas (`300`, `123.4`). Outro valor gera `invalid_argument` | calculate | DEC-751 | convention | n/a |
| `freight.R3` | Vale a tabela com `validFrom` ≤ `date` ≤ `validUntil`. Um dia sem tabela oficial nos dados gera `out_of_range`: a função nunca usa a tabela de outro período. `validFrom` é o dia em que o ato entra em vigor: o seguinte ao da publicação na Portaria 22/2026 e, pela nossa contagem dos três dias úteis, 7 de janeiro de 2027 na Resolução 6.097/2026 (DEC-751). `validUntil` é o dia anterior ao da tabela seguinte ou, na última, a data-limite da lei para a próxima atualização (20 de janeiro ou 20 de julho; terminar nela é leitura nossa, DEC-751) | calculate | `antt-portaria-suroc-22-2026`, art. 3º; D.O.U. 29/09/2026, Edição Extra; `antt-res-6097-2026`, art. 2º; D.O.U. 31/12/2026, Seção 1; `lc-95-1998`, art. 1º, parágrafo único; art. 8º, § 1º; `mgi-portaria-10334-2026`, art. 1º, I a III; `lei-13703-2018`, art. 5º, §§ 3º-A e 3º-B | official | read |
| `freight.R4` | `axles` é o total de eixos da composição, suspensos ou não, um inteiro de 2 em diante. Uma quantidade sem valor para a `table` e a `cargo` usa a imediatamente inferior que tem valor ou, se não há, a imediatamente superior: em `granel_solido`, 8 usa 7, 10 ou mais usa 9, e 2 ou 3 nas Tabelas B e D usam 4. Menos de 2 gera `invalid_argument` | calculate | `antt-res-5867-2020`, art. 4º, § 1º; art. 5º, § 5º; `antt-calculadora-frete`, nota 1 | official | read |
| `freight.R5` | `table` é `A` (veículo completo), `B` (só a unidade de tração), `C` (veículo completo, alto desempenho) ou `D` (só a unidade de tração, alto desempenho). `cargo` é `granel_solido`, `granel_liquido`, `frigorificada_ou_aquecida`, `conteinerizada`, `carga_geral`, `neogranel`, `perigosa_granel_solido`, `perigosa_granel_liquido`, `perigosa_frigorificada_ou_aquecida`, `perigosa_conteinerizada`, `perigosa_carga_geral` ou `carga_granel_pressurizada`. Outro valor gera `invalid_argument` | calculate | `antt-portaria-suroc-22-2026`, Anexo, Tabelas A–D; `antt-res-6097-2026`, Anexo, Tabelas A–D; `antt-res-5867-2020`, art. 5º, §§ 1º a 4º | official | read |
| `freight.R6` | `floor` = `distanceKm × ccd + cc + 0,92 × emptyReturnKm × ccd`, com aritmética exata. `ccd` é o coeficiente de deslocamento (R$/km) e `cc` o de carga e descarga (R$) | calculate | `antt-res-5867-2020`, art. 5º, §§ 1º e 6º | official | read |
| `freight.R7` | Só o valor final é arredondado, para 2 casas, metade para cima. É convenção deste projeto: nenhum texto oficial lido diz como arredondar, e a calculadora da ANTT dá o mesmo resultado (DEC-751) | calculate | DEC-751 | convention | n/a |

## Casos de borda

- Retorno vazio: o pagamento é obrigatório só para contêineres e para frotas específicas ou dedicadas (art. 3º, § 4º). A função não decide: quem chama informa `emptyReturnKm` quando ele é devido.
- Uma alta ou queda do diesel de 5% ou mais obriga a ANTT a publicar outra tabela antes de `validUntil` (Lei 13.703, art. 5º, § 3º). Até a biblioteca ser atualizada, ela responde com a tabela anterior; `act` e `validFrom` dizem qual foi usada.
- A Resolução 6.097/2026 não diz a data em que começa a valer. A nossa contagem dá 7 de janeiro de 2027; outras leituras dão 6 ou 8 de janeiro (DEC-751).
- Mais de um tipo de carga na mesma viagem: vale o da carga de maior valor no documento fiscal (art. 4º, § 2º).

## Exemplos

| Entrada | Função | Resultado | Regras | Origem do caso |
|---|---|---|---|---|
| `{"date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 7, "distanceKm": "300"}` | calculate | `{"floor": "3289.82", "ccd": "8.2316", "cc": "820.34", "axles": 7, "act": "Portaria SUROC nº 22/2026", "validFrom": "2026-09-30", "validUntil": "2027-01-06"}` | R3, R6 | derived |
| `{"date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 8, "distanceKm": "300"}` | calculate | `{"floor": "3289.82", "ccd": "8.2316", "cc": "820.34", "axles": 7, "act": "Portaria SUROC nº 22/2026", "validFrom": "2026-09-30", "validUntil": "2027-01-06"}` | R4 | derived |
| `{"date": "2026-10-15", "table": "A", "cargo": "conteinerizada", "axles": 7, "distanceKm": "300", "emptyReturnKm": "300"}` | calculate | `{"floor": "5559.71", "ccd": "8.2292", "cc": "819.69", "axles": 7, "act": "Portaria SUROC nº 22/2026", "validFrom": "2026-09-30", "validUntil": "2027-01-06"}` | R6 | derived |
| `{"date": "2027-07-20", "table": "A", "cargo": "granel_solido", "axles": 7, "distanceKm": "300"}` | calculate | `{"floor": "3274.80", "ccd": "8.1479", "cc": "830.43", "axles": 7, "act": "Resolução ANTT nº 6.097/2026", "validFrom": "2027-01-07", "validUntil": "2027-07-20"}` | R3 | derived |
| `{"date": "2026-09-29", "table": "A", "cargo": "granel_solido", "axles": 7, "distanceKm": "300"}` | calculate | `out_of_range` | R3 | convention |

A ANTT publica exemplos na página "Como calcular", com coeficientes antigos (300 km: 300 × 3,7867 + 347,13 = 1.483,14; retorno vazio de 300 km: 0,92 × 300 × 3,7872 = 1.045,27). A fórmula de R6 dá esses valores. O exemplo 3 da página (1.121,09) não bate com a própria conta que mostra (300 × 3,3068 + 129,09 = 1.121,13). A calculadora oficial, com a tabela da Portaria 22/2026, dá os valores dos casos de célula vazia (Tabela B, 3 eixos, 300 km: 2.139,54) e do empate (Tabela A, 3 eixos, 30 km: 709,905, mostrado como 709,91).

## Pontos em aberto

1. **Depois de `validUntil`.** Se a ANTT não publicar a tabela no prazo, a lei manda corrigir os valores pelo IPCA (art. 5º, § 3º-B), sem dizer como. A função gera `out_of_range` até haver tabela oficial.
