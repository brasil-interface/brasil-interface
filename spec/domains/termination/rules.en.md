# Termination pay (`termination`)

> Catalog (generated, do not edit): family `payroll` · `termination.calculate` (official, read)

> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

Itemized CLT termination pay calculation aid for four settled contract endings (`dismissal_without_cause`, `dismissal_for_cause`, `resignation`, `mutual_agreement`). **Calculation aid only, not legal advice**; excludes collective bargaining agreements, court rulings, stability periods, variable-pay averages, and tax withholdings (DEC-701).

On resignation with unworked notice (`indemnified`/`waived`), `noticePay` returns `0.00` and does not subtract the employer notice deduction (CLT art. 487, § 2º).

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `termination.calculate` | build | `(fields: record<TerminationInput>) -> record<TerminationResult>` | none | `invalid_argument` |

## Rules

| Rule | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `termination.R1` | Monetary amounts (`grossSalary`, `fgtsBalance`) are non-negative decimal strings with at most 2 decimal places and at most 15 integer digits; dates are ISO `YYYY-MM-DD` with `terminationDate >= admissionDate`; `expiredVacationPeriods` is a non-negative integer. | calculate | DEC-701 | convention | n/a |
| `termination.R2` | `terminationType` must be `dismissal_without_cause`, `dismissal_for_cause`, `resignation`, or `mutual_agreement`; `noticeMode` must be `worked`, `indemnified`, or `waived`. | calculate | `clt-1943`, arts. 477, 484-A, and 487 | official | read |
| `termination.R3` | Salary balance: a full month worked (including February ending on day 28 or 29) pays 30/30 (`grossSalary`); a partial month pays `(grossSalary / 30) * daysWorked` (capped at 30), rounded half-up (our own choice, DEC-701). | calculate | `clt-1943`, art. 64 | official | read |
| `termination.R4` | Proportional notice: `0` days for cause; `30` days for resignation; `min(90, 30 + 3 * completedYears)` for dismissal without cause and mutual agreement (Lei nº 12.506/2011). When `noticeMode == "indemnified"`, pays 100% for dismissal without cause and 50% for mutual agreement (CLT art. 484-A), projecting notice days into service time. | calculate | `lei-12506-2011`, art. 1º; `clt-1943`, art. 484-A and art. 487, § 1º | official | read |
| `termination.R5` | Proportional 13th salary (`0.00` for cause): 1/12 per month with >= 15 days worked from January of `terminationDate`'s year (or `admissionDate` if later) through the projected indemnified notice end, combining any projected month in the following year (can exceed 12/12 when notice crosses into January and the prior year's 13th is unpaid). | calculate | `lei-4090-1962`, art. 1º, §§ 1º and 2º | official | read |
| `termination.R6` | Proportional vacation (`0.00` for cause) and expired vacation plus constitutional 1/3: 1/12 per month of the current acquisition period (remainder >= 15 days counts as 1/12), plus `expiredVacationPeriods * grossSalary` and 1/3 on each part. A month of the acquisition period starts on the day of the admission, always counted from the admission date; when a month does not have that day, it starts on the 1st of the next month (DEC-804). | calculate | `clt-1943`, arts. 130, 146 and 147; `lei-810-1949`, arts. 1º to 3º; `lei-10406-2002`, art. 132, § 3º | official | read |
| `termination.R7` | FGTS fine: 40% of `fgtsBalance` for dismissal without cause, 20% for mutual agreement (CLT art. 484-A), and 0% otherwise. `totalGross` sums all pay parts (excluding `fgtsFine`). | calculate | `lei-8036-1990`, art. 18, § 1º; `clt-1943`, art. 484-A, I, "b" | official | read |
