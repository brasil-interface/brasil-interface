# Minimum freight floor (`freight`)

> Catalog (generated, do not edit): family `transport` · `freight.calculate` (official, read)

> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

The minimum freight floor is the lowest price that may be paid, by law, for a full-load truck trip. ANTT publishes the coefficients; the function applies the formula of Resolution 5.867/2020 to the table in force on the day. The toll is not part of the floor and is paid on top (art. 3, § 3); profit, taxes and administration costs are also left out (§ 1).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `antt-portaria-suroc-22-2026` | Portaria SUROC nº 22/2026 | 1 | art. 1º, 3º; Anexo, Tabelas A–D | read | Published 2026-09-29, in force from 2026-09-30 |
| `antt-res-6097-2026` | Resolução ANTT nº 6.097/2026 | 1 | art. 2º; Anexo, Tabelas A–D | read | Published 2026-12-31, in force from 2027-01-07 by our count |
| `antt-res-5867-2020` | Resolução ANTT nº 5.867/2020, compiled text | 1 | art. 3º a 5º | read | As amended by Resolution 6.076/2026 |
| `antt-como-calcular` | ANTT, "Como calcular" page | 1 | Examples 1 to 5; Observações | read | Examples with older coefficients |
| `antt-calculadora-frete` | ANTT, minimum floor calculator | 1 | note 1; results for invented trips | read | Read on 2026-12-30, with Portaria 22/2026 |
| `lei-13703-2018` | Lei 13.703/2018, as amended by Lei 15.485/2026 | 1 | art. 5º, §§ 3º, 3º-A, 3º-B | read | Update by 20 January and 20 July |
| `lc-95-1998` | Lei Complementar 95/1998 | 1 | art. 1º, parágrafo único; art. 8º, § 1º | read | How to count the days until an act is in force |
| `mgi-portaria-10334-2026` | Portaria MGI nº 10.334/2026 | 1 | art. 1º, I a III | read | Days without work in Brasília in January 2027 |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `freight.calculate` | convert | `(fields: record<FreightInput>) -> record<FreightResult>` | none | `invalid_input`, `invalid_argument`, `out_of_range` |

`FreightInput = { date: date, table: string, cargo: string, axles: int, distanceKm: decimal, emptyReturnKm: optional<decimal> }`

`FreightResult = { floor: decimal, ccd: decimal, cc: decimal, axles: int, act: string, validFrom: date, validUntil: date }`. `axles` is the column used (R4); `act` is the official act of the table.

## Normalisation

No field is trimmed (dates: C-SIG-10). The checks follow the order of the rules: R1, R2, R3, R4, R5 (`table`, then `cargo`).

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `freight.R1` | `date` is the day of the trip, a day that exists, `YYYY-MM-DD`. Any other value raises `invalid_input` | calculate | C-SIG-10 | convention | n/a |
| `freight.R2` | `distanceKm` is the loaded distance, above zero. `emptyReturnKm` is the distance of the empty return, zero or more; zero when absent. Both have 1 to 6 digits and, if any, a point and 1 to 3 places (`300`, `123.4`). Any other value raises `invalid_argument` | calculate | DEC-751 | convention | n/a |
| `freight.R3` | The table in force has `validFrom` ≤ `date` ≤ `validUntil`. A day with no official table in the data raises `out_of_range`: the function never uses the table of another period. `validFrom` is the day the act comes into force: the day after publication for Portaria 22/2026 and, by our count of its three working days, 7 January 2027 for Resolution 6.097/2026 (DEC-751). `validUntil` is the day before the next table or, in the last one, the legal deadline of the next update (20 January or 20 July; ending on it is our reading, DEC-751) | calculate | `antt-portaria-suroc-22-2026`, art. 3º; D.O.U. 29/09/2026, Edição Extra; `antt-res-6097-2026`, art. 2º; D.O.U. 31/12/2026, Seção 1; `lc-95-1998`, art. 1º, parágrafo único; art. 8º, § 1º; `mgi-portaria-10334-2026`, art. 1º, I a III; `lei-13703-2018`, art. 5º, §§ 3º-A e 3º-B | official | read |
| `freight.R4` | `axles` is every axle of the vehicle combination, lifted or not, a whole number, 2 or more. A count with no value for the `table` and the `cargo` uses the next lower one that has a value or, if there is none, the next higher one: in `granel_solido`, 8 uses 7, 10 or more uses 9, and 2 or 3 in Tables B and D use 4. Less than 2 raises `invalid_argument` | calculate | `antt-res-5867-2020`, art. 4º, § 1º; art. 5º, § 5º; `antt-calculadora-frete`, nota 1 | official | read |
| `freight.R5` | `table` is `A` (whole vehicle), `B` (tractor unit only), `C` (whole vehicle, high performance) or `D` (tractor unit only, high performance). `cargo` is `granel_solido`, `granel_liquido`, `frigorificada_ou_aquecida`, `conteinerizada`, `carga_geral`, `neogranel`, `perigosa_granel_solido`, `perigosa_granel_liquido`, `perigosa_frigorificada_ou_aquecida`, `perigosa_conteinerizada`, `perigosa_carga_geral` or `carga_granel_pressurizada`. Any other value raises `invalid_argument` | calculate | `antt-portaria-suroc-22-2026`, Anexo, Tabelas A–D; `antt-res-6097-2026`, Anexo, Tabelas A–D; `antt-res-5867-2020`, art. 5º, §§ 1º a 4º | official | read |
| `freight.R6` | `floor` = `distanceKm × ccd + cc + 0.92 × emptyReturnKm × ccd`, in exact arithmetic. `ccd` is the distance coefficient (R$/km) and `cc` the loading and unloading one (R$) | calculate | `antt-res-5867-2020`, art. 5º, §§ 1º e 6º | official | read |
| `freight.R7` | Only the final amount is rounded, to 2 places, half up. It is a convention of this project: no official text read says how to round, and the ANTT calculator gives the same result (DEC-751) | calculate | DEC-751 | convention | n/a |

## Edge cases

- Empty return: the payment is mandatory only for containers and for specific or dedicated fleets (art. 3, § 4). The function does not decide: the caller passes `emptyReturnKm` when it is due.
- A diesel price change of 5% or more makes ANTT publish another table before `validUntil` (Lei 13.703, art. 5, § 3). Until the library is updated it answers with the earlier table; `act` and `validFrom` tell which one was used.
- Resolution 6.097/2026 does not state the day it starts. Our count gives 7 January 2027; other readings give 6 or 8 January (DEC-751).
- More than one cargo type in one trip: use that of the cargo with the highest value in the fiscal document (art. 4, § 2).

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `{"date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 7, "distanceKm": "300"}` | calculate | `{"floor": "3289.82", "ccd": "8.2316", "cc": "820.34", "axles": 7, "act": "Portaria SUROC nº 22/2026", "validFrom": "2026-09-30", "validUntil": "2027-01-06"}` | R3, R6 | derived |
| `{"date": "2026-10-15", "table": "A", "cargo": "granel_solido", "axles": 8, "distanceKm": "300"}` | calculate | `{"floor": "3289.82", "ccd": "8.2316", "cc": "820.34", "axles": 7, "act": "Portaria SUROC nº 22/2026", "validFrom": "2026-09-30", "validUntil": "2027-01-06"}` | R4 | derived |
| `{"date": "2026-10-15", "table": "A", "cargo": "conteinerizada", "axles": 7, "distanceKm": "300", "emptyReturnKm": "300"}` | calculate | `{"floor": "5559.71", "ccd": "8.2292", "cc": "819.69", "axles": 7, "act": "Portaria SUROC nº 22/2026", "validFrom": "2026-09-30", "validUntil": "2027-01-06"}` | R6 | derived |
| `{"date": "2027-07-20", "table": "A", "cargo": "granel_solido", "axles": 7, "distanceKm": "300"}` | calculate | `{"floor": "3274.80", "ccd": "8.1479", "cc": "830.43", "axles": 7, "act": "Resolução ANTT nº 6.097/2026", "validFrom": "2027-01-07", "validUntil": "2027-07-20"}` | R3 | derived |
| `{"date": "2026-09-29", "table": "A", "cargo": "granel_solido", "axles": 7, "distanceKm": "300"}` | calculate | `out_of_range` | R3 | convention |

ANTT publishes examples on its "Como calcular" page, with older coefficients (300 km: 300 × 3.7867 + 347.13 = 1,483.14; empty return of 300 km: 0.92 × 300 × 3.7872 = 1,045.27). The R6 formula gives those values. Example 3 of the page (1,121.09) does not match the sum it shows (300 × 3.3068 + 129.09 = 1,121.13). The official calculator, with the table of Portaria 22/2026, gives the values of the blank cell cases (Table B, 3 axles, 300 km: 2,139.54) and of the tie (Table A, 3 axles, 30 km: 709.905, shown as 709.91).

## Open points

1. **After `validUntil`.** If ANTT misses the deadline, the law has the values updated by the IPCA index (art. 5, § 3-B), without saying how. The function raises `out_of_range` until there is an official table.
