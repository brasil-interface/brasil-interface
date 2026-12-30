# Rent (`rent`)

> Catalog (generated, do not edit): family `payments` · `rent.adjust` (official, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

Applies to the rent the accumulated change of an index, month by month, by the method of the Banco Central citizen calculator. The index is the one in the contract. The library holds no index: the caller passes the monthly changes, for example those of `bcbSgs.ipca` (IPCA, series 433) or those of `bcbSgs.getSeries` with series 28655 (IGP-M, the one the citizen calculator uses). They are the months of the period, first to last: in a yearly adjustment, the 12 months since the last one.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `bcb-calculadora-metodologia` | BCB, citizen calculator, method of the price indexes | 1 | Method; examples 1 and 2 | read | Product of the monthly changes; IGP-M series |
| `lei-10192-2001` | Lei 10.192/2001 | 1 | art. 2 | read | An adjustment more often than yearly is void |
| `lei-8245-1991` | Lei 8.245/1991 (tenancy law) | 1 | art. 17, 18, 85 | read | The parties choose the index; the minimum wage and exchange rates are not allowed |
| `lei-10406-2002` | Lei 10.406/2002 (Civil Code) | 1 | art. 389, sole paragraph | read | IPCA when no index was agreed |
| `bcb-sgs-28655` | BCB SGS, series 28655 | 1 | 12/2024 to 11/2026 | read | Monthly IGP-M, for the examples |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `rent.adjust` | convert | `(amount: decimal, monthlyRates: list<decimal>) -> record<RentAdjustment>` where `RentAdjustment = { amount: decimal, factor: decimal }` | none | `invalid_input`, `invalid_argument`, `out_of_range` |

## Normalisation

`amount` follows C-NORM-1, C-NORM-2 (trim), C-NORM-4 and C-NORM-8, as in `currency.format`. The items of `monthlyRates` are not trimmed.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `rent.R1` | `amount` is the rent of today in reais, in the form `currency.format` accepts: ASCII digits and, if any, a point and one or two places. Any other value raises `invalid_input` | adjust | `currency.format`, C-NORM-8 | convention | n/a |
| `rent.R2` | `monthlyRates` lists the change of each month in percent, as the SGS API writes it: a `-` when negative, 1 to 3 digits and, if any, a point and 1 to 10 places (`0.52`, `-0.4881646067`). Each is above -100. A value that is not a list, or a wrong item, raises `invalid_argument` | adjust | DEC-407 | convention | n/a |
| `rent.R3` | The list has at least 12 months: an adjustment more often than once a year is void. The cap of 600 months is ours (DEC-407). Anything else raises `invalid_argument` | adjust | `lei-10192-2001` art. 2 § 1 | official | read |
| `rent.R4` | The accumulated factor is the product of `1 + change / 100` over every month, the first and the last included. The product is exact, with no rounding on the way | adjust | `bcb-calculadora-metodologia` Metodologia | official | read |
| `rent.R5` | `factor` is the product rounded to 8 places, half up | adjust | DEC-407 | convention | n/a |
| `rent.R6` | `amount` of the result is the rent times `factor`, rounded to 2 places, half up | adjust | DEC-407 | convention | n/a |
| `rent.R7` | A factor below 1 lowers the rent. The function applies no floor: a clause against a fall belongs to the contract, and the caller compares the values | adjust | DEC-408 | convention | n/a |
| `rent.R8` | A rent, of today or adjusted, of R$ 1,000,000,000,000.00 or more raises `out_of_range` | adjust | `currency.convertToWords` | convention | n/a |

Worked example for R4 and R5. The citizen calculator gives 1.0929994 for the IPCA from 01/2003 to 12/2003. The exact product is 1.092999493…: the page cuts at the seventh place and here `factor` is `1.09299949`.

## Edge cases

- A contract with no agreed index: the law sets the IPCA for the correction of a debt (`lei-10406-2002`, art. 389, sole paragraph). Whether it covers the adjustment of a contract is a question of law; the function does not decide.
- The minimum wage, exchange rates and foreign currency cannot adjust a rent (`lei-8245-1991`, art. 17 and 85). The function sees only numbers and cannot tell.
- A month with no index published yet: `bcbSgs` returns fewer points. Check that the list has the number of months of the period.

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `"1000.00", ["2.25", "1.57", "1.23", "0.97", "0.61", "-0.15", "0.20", "0.34", "0.78", "0.29", "0.34", "0.52"]` | adjust | `{"amount": "1093.00", "factor": "1.09299949"}` | R4, R6 | derived |
| `"2500.00", ["0.52", "0.16", "1.31", "0.56", "0.43", "0.26", "0.24", "0.26", "-0.11", "0.48", "0.09", "0.18"]` | adjust | `{"amount": "2611.55", "factor": "1.04461836"}` | R4, R6 | derived |
| `"2500.00", ["0.9355546153", "0.2682950862", "1.0608981699", "-0.3363784843", "0.2368053764", "-0.4881646067", "-1.6677194047", "-0.7663587800", "0.3568734454", "0.4159580961", "-0.3606222124", "0.2681883748"]` | adjust | `{"amount": "2497.29", "factor": "0.99891526"}` | R4, R7 | derived |
| `"1000.00", ["0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00"]` | adjust | `invalid_argument` | R3 | convention |

## Open points

1. **Rounding (DEC-407).** No source read says how to round the rent or how many places the factor has.
2. **A function that fetches the index.** Joining the fetch and the calculation would put network code in the core package, which the project rule forbids. A version in the `apis` package can come later.
