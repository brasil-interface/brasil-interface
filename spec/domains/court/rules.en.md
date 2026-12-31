# Courts by CNJ code (`court`)

> Catalog (generated, do not edit): family `legal-and-registries` · `court.get` (official, read), `court.isValid` (official, read), `court.list` (official, read)

## What it is

The single case number (`NNNNNNN-DD.AAAA.J.TR.OOOO`) gives the court in three digits: `J`, the branch, and `TR`, the court. `court` gives the name and acronym of that code, with no network. The domain only adds: `legalProcess` and what `legalProcess.getInfo` returns do not change.

## Sources

| Id | Source | Tier | Location | Status | Notes |
|---|---|---|---|---|---|
| `cnj-res-65-2008-compilada` | CNJ, Resolution 65/2008, compiled text | 1 | art. 1, §§ 4 and 5; Annexes I to VII | read | decides the codes; it already has Resolution 477/2022 (TRF6, 4.06) |
| `cnj-tribunais` | CNJ, directory of courts | 1 | whole page | read | name and acronym; the page has no date |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `court.isValid` | predicate | `(value: string) -> bool` | none | none (returns false) |
| `court.get` | lookup | `(value: string) -> CourtInfo or none` | none | none (C-NULL-1) |
| `court.list` | list | `() -> list of CourtInfo` | none | none |

## Rules

| Rule id | Statement | Applies to | Source (id + location) | Provenance | Status |
|---|---|---|---|---|---|
| `court.R1` | In the single case number, `J` is one digit and gives the branch of the judiciary, and `TR` is two digits and gives the court. In branch 7, `TR` from 01 to 12 is the military judicial circuit | all | cnj-res-65-2008-compilada (art. 1º, §§ 4º e 5º) | official | read |
| `court.R2` | The table `data.court` has the 107 codes of Annexes I to VII: 100, 200 and 300; 401 to 406 and 490; 500 to 524 and 590; 600 to 627; 700 to 712; 801 to 827; 913, 921 and 926. The annex decides the code. The name and the acronym are those of the CNJ directory of courts. A military circuit is not in the directory and takes the name in Annex V | all | cnj-res-65-2008-compilada (Anexos I a VII); cnj-tribunais (nome e sigla de cada tribunal) | official | read |
| `court.R3` | The directory prints no acronym for the CNJ itself, for the 27 regional electoral courts or for the 12 military circuits. For them the library uses `CNJ`, `TRE-` with the state's abbreviation (`TRE-SP`) and the number with `CJM` (`1ª CJM`). `TRE-` and `CJM` are our labels, not the source's (DEC-752) | all | C-* | convention | - |
| `court.R4` | Normalisation. A value that is not text is not a value (C-NORM-1). Text of more than 256 code points, counted before trim, is refused (C-NORM-8). Then the leading and trailing whitespace is removed (C-NORM-2). The separators are the dot, the hyphen and the ASCII space, at any position, and are removed (C-NORM-3). Three ASCII digits remain, `JTR`. Any other character makes the value invalid (C-NORM-4) | all | C-* | convention | - |
| `court.R5` | `isValid` tells whether the value, after R4, is one of the 107 codes of R2. It never raises | all | C-* | convention | - |
| `court.R6` | `get` returns the record of the code: `code` is the three digits with no separator (C-NORM-6), `branch` is the `J`, `court` is the `TR`, `acronym` is the acronym and `name` is the name. A value that is not one of the 107 codes gives none (C-NULL-1). It never raises | all | C-* | convention | - |
| `court.R7` | `list` returns the 107 records, in ascending code order (C-NULL-2) | all | C-* | convention | - |

## Edge cases

- `6.25` is the TRE of Sergipe and `6.26` is that of São Paulo, as in `8.25` and `8.26`. Art. 1, § 5 asks for alphabetical order, but the annexes put Sergipe before São Paulo. The annex decides.
- `4.90` and `5.90` are the councils of the Federal and Labour Justice. There is no `6.90`.
- Branch 9 has only three courts: 13, 21 and 26.
- A branch 7 code from 01 to 12 is not a court, it is a circuit.
