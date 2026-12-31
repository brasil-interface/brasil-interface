# Payroll (`payroll`)

> Catalog (generated, do not edit): family `payroll` · `payroll.calculateFgts` (official, read), `payroll.calculateInss` (consensus, cited), `payroll.calculateIrpf` (consensus, cited), `payroll.calculateSalary` (consensus, cited)

> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

Monthly calculation of employee INSS contribution, withheld IRRF (including the Lei nº 15.270/2025 monthly reduction), and employer FGTS deposit, using only official government tables in force for the requested reference month (`YYYY-MM`).

## Tables in force

- **INSS 2026** (`2026-01` to `2026-12`): Portaria Interministerial MPS/MF nº 13, of 9 January 2026. Floor R$ 1,621.00; ceiling R$ 8,475.55. As of 2026-12-30, the 2027 INSS table has not yet been published. Months without a published table raise `out_of_range`.
- **IRPF 2026** (`2026-01` to `2026-12`): Lei nº 15.191/2025 (progressive brackets, R$ 189.59 dependent deduction, R$ 607.20 monthly simplified discount) and Lei nº 15.270/2025 (monthly reduction up to R$ 312.89 for gross taxable income up to R$ 5,000.00, and `978.62 - 0.133145 * gross` from R$ 5,000.01 to R$ 7,350.00).
- **FGTS**: Lei nº 8.036/1990, art. 15 (8% standard, 2% apprentice).

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `payroll.calculateInss` | build | `(fields: record<InssInput>) -> record<InssResult>` | none | `invalid_argument`, `out_of_range` |
| `payroll.calculateIrpf` | build | `(fields: record<IrpfInput>) -> record<IrpfResult>` | none | `invalid_argument`, `out_of_range` |
| `payroll.calculateFgts` | build | `(fields: record<FgtsInput>) -> record<FgtsResult>` | none | `invalid_argument` |
| `payroll.calculateSalary` | build | `(fields: record<SalaryInput>) -> record<SalaryResult>` | none | `invalid_argument`, `out_of_range` |

## Rules

| Rule | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `payroll.R1` | Monetary amounts are non-negative decimal strings with at most two decimal places and at most 15 integer digits; otherwise `invalid_argument` is raised. | calculateInss, calculateIrpf, calculateFgts, calculateSalary | DEC-700 | convention | n/a |
| `payroll.R2` | `month` must have the format `YYYY-MM` with month `01` to `12`; otherwise `invalid_argument` is raised. | calculateInss, calculateIrpf, calculateSalary | DEC-700 | convention | n/a |
| `payroll.R3` | A reference month without an official table in force raises `out_of_range`, with no silent fallback to an older table. | calculateInss, calculateIrpf, calculateSalary | DEC-700 | convention | n/a |
| `payroll.R4` | Employee INSS applies the progressive rates of the table in force per salary bracket, truncating each bracket to two decimal places before summing, capped at the period ceiling. | calculateInss, calculateIrpf, calculateSalary | `inss-tabela-2026`, 2026 table (Portaria MPS/MF nº 13/2026) | consensus | cited |
| `payroll.R5` | IRRF automatically chooses the larger of legal deductions (INSS + dependents × 189.59 + alimony + other deductions) and the simplified discount (607.20) (when they are equal, the legal deductions are used and `usedSimplified` is `false`), applies the progressive table, and then subtracts the Lei nº 15.270/2025 monthly reduction. Each product (base × rate and 0.133145 × gross salary) is rounded half-up to 2 decimal places before the subtraction (DEC-700). `dependents` is a whole number from 0 up (default 0); otherwise `invalid_argument` is raised. | calculateIrpf, calculateSalary | `rfb-tabelas-irpf-2026`, 2026 monthly progressive table and reduction table; `sipec-comunica-566295`, examples 1 to 7 (rounding) | official | read |
| `payroll.R6` | Monthly FGTS applies 8% (`standard`) or 2% (`apprentice`) to gross salary, truncated to two decimal places. | calculateFgts, calculateSalary | `lei-8036-1990`, art. 15, caput and § 7º | official | read |
| `payroll.R7` | `calculateSalary` combines INSS, IRRF, and FGTS and returns `netSalary = grossSalary - inss - irpf` only (alimony and other deductions are not subtracted from `netSalary`). | calculateSalary | DEC-700 | convention | n/a |
