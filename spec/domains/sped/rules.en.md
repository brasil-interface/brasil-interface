# SPED (`sped`)

> Catalog (generated, do not edit): family `payroll` · `sped.checkStructure` (consensus, cited)

> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

Offline pre-submission structural checker for **unsigned** pipe-delimited SPED **EFD-ICMS/IPI** text files **before digital signing** (`0000`, `x990`, `9900`, `9990`, `9999`) to catch common PVA rejections before sending. Sends nothing (DEC-702).

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `sped.checkStructure` | convert | `(value: string) -> record<SpedCheckResult>` | none | `invalid_input` |

## Rules

| Rule | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `sped.R1` | Input must be a non-empty string (not whitespace-only); otherwise `invalid_input` is raised. | checkStructure | DEC-702 | convention | n/a |
| `sped.R2` | Every line must start and end with `|` (`bad_framing`) and its first field must be a 4-character uppercase alphanumeric register code (`bad_register`). A line that is only `|` is `bad_framing`: a single `|` is not both the start and the end. | checkStructure | `ato-cotepe-icms-44-2018`, Sole Annex, section 2 (pipe delimiter and field structure) | consensus | cited |
| `sped.R3` | The first line must be register `0000` (`missing_opening`) and the last line must be register `9999` (`missing_closing`). | checkStructure | `ato-cotepe-icms-44-2018`, registers 0000 and 9999 | consensus | cited |
| `sped.R4` | Field `QTD_LIN` of register `9999` must equal the total number of lines in the file (`line_count_mismatch`). A count (here, in R5 and in R6) is written with digits only: leading zeros are accepted; a sign, a space or a decimal point is not. | checkStructure | `ato-cotepe-icms-44-2018`, register 9999, field 02 (`QTD_LIN`) | consensus | cited |
| `sped.R5` | When present, field `QTD_LIN_X` of each block closer (`x990`, including `9990`) must equal the number of lines in that block (`block9_count_mismatch` for `9990`, `block_count_mismatch` for others). | checkStructure | `ato-cotepe-icms-44-2018`, register 9990, field 02 (`QTD_LIN_9`) | consensus | cited |
| `sped.R6` | Each register `9900` declares `REG_BLC` and `QTD_REG_BLC`, which must equal the actual count (`register_count_mismatch`); duplicate `9900` rows (`duplicate_register_count`) and, when at least one `9900` row is present, present registers missing a `9900` row (`missing_register_count`) are also reported. Registers missing a `9900` row are listed in the order of their code, digits before letters. | checkStructure | `ato-cotepe-icms-44-2018`, register 9900, fields 02 and 03 | consensus | cited |
| `sped.R7` | In register `0000`, when fields 4 and 5 (`DT_INI` and `DT_FIN`, `DDMMYYYY` format) are 8-digit strings, they must be valid calendar dates with `DT_INI <= DT_FIN` (`invalid_date_range`). | checkStructure | `ato-cotepe-icms-44-2018`, register 0000, fields 04 and 05 | consensus | cited |
