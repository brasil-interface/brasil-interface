# Legal deadlines (`legalDeadline`)

> Catalog (generated, do not edit): family `calendar` · `legalDeadline.getAdministrativeDueDate` (official, read), `legalDeadline.getCivilDueDate` (official, read), `legalDeadline.getCriminalDueDate` (consensus, read), `legalDeadline.getUrgentCriminalDueDate` (consensus, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

Tells on which day a deadline in days falls due. Each function follows one law: `getCivilDueDate` the CPC and the CLT (business days), `getCriminalDueDate` and `getUrgentCriminalDueDate` the CPP (calendar days), `getAdministrativeDueDate` Lei 9.784/1999 (calendar days). The library knows the national and state holidays and the days without court hours that federal law sets. Municipal holidays, optional days off and suspensions by a court act change from place to place: the caller passes them in `closedDays`. The result helps to check a count and does not replace reading the court's own act.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `lei-13105-2015` | Lei 13.105/2015 (CPC) | 1 | art. 216, 219, 220, 224 | read | Business days, recess, and the rule for the first and the last day |
| `decreto-lei-5452-1943` | Decreto-Lei 5.452/1943 (CLT) | 1 | art. 775, 775-A | read | The same count in labour procedure |
| `decreto-lei-3689-1941` | Decreto-Lei 3.689/1941 (CPP) | 1 | art. 798, 798-A | read | Calendar days, extension, and the recess with its exceptions |
| `lei-1408-1951` | Lei 1.408/1951 | 1 | art. 3; art. 5 | read | A deadline that starts or ends on a Saturday; days without court hours |
| `decreto-lei-8292-1945` | Decreto-Lei 8.292/1945 | 1 | art. 1 | read | 8 December, Justice Day |
| `lei-5010-1966` | Lei 5.010/1966 | 1 | art. 62 | read | Holidays of the federal courts and the superior courts |
| `stf-sumula-310` | STF, Súmula 310 | 2 | text | read | Start of the deadline after notice on a Friday. Read in a JurisWay copy: the STF site refuses automated access |
| `lei-9784-1999` | Lei 9.784/1999 | 1 | art. 66, 67 | read | Federal administrative procedure |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `legalDeadline.getCivilDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null`, `federalCourt: bool = false` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |
| `legalDeadline.getCriminalDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null`, `federalCourt: bool = false` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |
| `legalDeadline.getUrgentCriminalDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null`, `federalCourt: bool = false` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |
| `legalDeadline.getAdministrativeDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |

## Normalisation

Dates are not trimmed (C-SIG-10, DEC-262).

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `legalDeadline.R1` | `date` is a day that exists, `YYYY-MM-DD`. Any other value raises `invalid_input` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | C-SIG-10 | convention | n/a |
| `legalDeadline.R2` | `days` is a whole number, 1 or more. Any other value raises `invalid_argument` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | DEC-404 | convention | n/a |
| `legalDeadline.R3` | `closedDays` lists the days without office hours that the library does not know. Each item is a day that exists, `YYYY-MM-DD`; the order does not matter and items may repeat. A value that is not a list, or a wrong item, raises `invalid_argument`. These days count as holidays | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | DEC-405 | convention | n/a |
| `legalDeadline.R4` | `date` is the day of the start: the day the law takes the notice, the publication or the service as done. It is never counted, and the due day is. The function does not move `date`, even when it is not a business day | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | `lei-13105-2015` art. 224; `decreto-lei-3689-1941` art. 798 § 1; `lei-9784-1999` art. 66 | official | read |
| `legalDeadline.R5` | A court business day is a business day of `date.isBusinessDay` that is not Carnival Tuesday (47 days before Easter), nor 8 December, nor in `closedDays` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate | `lei-13105-2015` art. 216; `lei-1408-1951` art. 5; `decreto-lei-8292-1945` art. 1 | official | read |
| `legalDeadline.R6` | With `federalCourt`, these are not court business days either: 20 December to 6 January; the Wednesday of Holy Week to Easter Sunday; Carnival Monday; 11 August; 1 and 2 November. It applies to the federal courts and the superior courts | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate | `lei-5010-1966` art. 62 | official | read |
| `legalDeadline.R7` | The civil deadline counts only the court business days after `date`, outside the recess of R8. It falls due on day number `days` | getCivilDueDate | `lei-13105-2015` art. 219, 224; `decreto-lei-5452-1943` art. 775 | official | read |
| `legalDeadline.R8` | From 20 December to 20 January, inclusive, the deadline is suspended: no day counts, and it neither starts nor falls due there. `getUrgentCriminalDueDate` counts without the suspension, for the exceptions of art. 798-A: a defendant in custody, Lei Maria da Penha, and urgent measures | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate | `lei-13105-2015` art. 220; `decreto-lei-5452-1943` art. 775-A; `decreto-lei-3689-1941` art. 798-A | official | read |
| `legalDeadline.R9` | With `uf`, the holidays of the state count too, as in `date.isBusinessDay`. An unknown UF raises `invalid_argument`. A UF with a holiday on hold raises `unsupported` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | `date.isBusinessDay`, C-NORM-9, DEC-57 | convention | n/a |
| `legalDeadline.R10` | The criminal deadline starts on the first court business day after `date`, outside the recess of R8. That is day 1 | getCriminalDueDate, getUrgentCriminalDueDate | `stf-sumula-310` texto; `lei-1408-1951` art. 3 | consensus | read |
| `legalDeadline.R11` | From day 1 on, every day counts, except those of the recess of R8. If day number `days` is not a court business day, the deadline falls due on the next one that is, outside the recess | getCriminalDueDate, getUrgentCriminalDueDate | `decreto-lei-3689-1941` art. 798; `lei-1408-1951` art. 3 | official | read |
| `legalDeadline.R12` | The administrative deadline counts every day after `date`, with no suspension. If day number `days` is not a business day of `date.isBusinessDay` or is in `closedDays`, it falls due on the next business day that is not | getAdministrativeDueDate | `lei-9784-1999` art. 66, 67 | official | read |
| `legalDeadline.R13` | The rules of today apply to any year: the count, the days without court hours of R5 and R6, and the recess of R8. Only the holidays of `date` follow their own time in force | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | DEC-406 | convention | n/a |
| `legalDeadline.R14` | A due day after 9999-12-31 raises `out_of_range` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | `date.addBusinessDays` | convention | n/a |

## Edge cases

- Publication in the electronic court gazette: the publication date is the first business day after the text is made available (CPC, art. 224 § 2). The caller passes the publication date.
- A day with short hours or with the system down: it counts in the middle of a civil deadline, but it moves the start and the due day (CPC, art. 224 § 1). Because the function does not move `date` (R4), the caller defers `date` before calling when it falls on the start, and puts the day in `closedDays` when it falls on the due day.
- A doubled deadline: the caller doubles `days`.
- A deadline in hours, months or years: out.
- A deadline of substantive law, such as limitation: out. CPC, art. 219, sole paragraph, covers procedural deadlines only.

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `"2026-03-02", 15, []` | getCivilDueDate | `"2026-03-23"` | R7 | derived |
| `"2026-03-02", 15, ["2026-03-19"]` | getCivilDueDate | `"2026-03-24"` | R3, R7 | derived |
| `"2026-02-16", 1, []` | getCivilDueDate | `"2026-02-18"` | R5 | derived |
| `"2026-02-13", 1, [], {"federalCourt": true}` | getCivilDueDate | `"2026-02-18"` | R6 | derived |
| `"2026-12-07", 1, []` | getCivilDueDate | `"2026-12-09"` | R5 | derived |
| `"2026-07-08", 1, [], {"uf": "SP"}` | getCivilDueDate | `"2026-07-10"` | R9 | derived |
| `"2025-12-19", 5, []` | getCivilDueDate | `"2026-01-27"` | R8 | derived |
| `"2026-12-10", 15, []` | getCivilDueDate | `"2027-02-02"` | R8 | derived |
| `"2026-03-06", 5, []` | getCriminalDueDate | `"2026-03-13"` | R10 | derived |
| `"2026-03-05", 3, []` | getCriminalDueDate | `"2026-03-09"` | R11 | derived |
| `"2025-12-17", 5, []` | getCriminalDueDate | `"2026-01-23"` | R8 | derived |
| `"2025-12-17", 5, []` | getUrgentCriminalDueDate | `"2025-12-22"` | R8 | derived |
| `"2026-03-02", 10, []` | getAdministrativeDueDate | `"2026-03-12"` | R12 | derived |
| `"2026-03-06", 10, []` | getAdministrativeDueDate | `"2026-03-16"` | R12 | derived |
| `"2026-04-11", 10, []` | getAdministrativeDueDate | `"2026-04-22"` | R12 | derived |
| `"2026-03-02", 10, ["2026-03-12", "2026-03-13"]` | getAdministrativeDueDate | `"2026-03-16"` | R3, R12 | derived |
| `"2025-12-19", 5, []` | getAdministrativeDueDate | `"2025-12-24"` | R12 | derived |

## Open points

1. **Older rules (DEC-406).** A deadline from before the 2015 CPC, or before Lei 14.365/2022 in criminal cases, followed another count.
2. **State and municipal administrative procedure.** Each has its own law. `getAdministrativeDueDate` fits only where the count is that of Lei 9.784/1999.
3. **Súmula 310.** The text came from a copy, because the STF site refused automated reading.
