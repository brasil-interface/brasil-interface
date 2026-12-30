# CT-e access key (`cteKey`)

> Catalog (generated, do not edit): family `fiscal-keys` · `cteKey.build` (official, read), `cteKey.format` (official, read), `cteKey.getInfo` (official, read), `cteKey.isValid` (official, read), `cteKey.parse` (official, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

The access key identifies one electronic transport document. It has the same 44-character layout and check digit as the NF-e key (`nfeKey`), which accepts any model. Here the model must be `57` (CT-e), `64` (GTV-e) or `67` (CT-e OS). From July 2026 the root and branch of the issuer CNPJ may have letters.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `cte-moc-400` | CT-e taxpayer manual (MOC) 4.00, overview | 1 | §2.1.4, §7.3, §7.4, regra L03, p. 46 | read | Key layout, check digit and how SEFAZ validates a key. The example of §7.3 uses a key of model 55 |
| `cte-moc-400-anexo-i` | CT-e MOC, Annex I: layout | 1 | fields of the ide group | read | Size and values of series, number, emission type and numeric code |
| `nfe-ntcj-2025-001` | Joint Technical Note 2025.001 (alphanumeric CNPJ) | 1 | §5 | read | Also covers CT-e, CT-e OS and GTV-e. Gives the regex and the calculation with letters |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `cteKey.isValid` | predicate | `(value: string) -> bool` | none | none |
| `cteKey.format` | format | `(value: string) -> string` | none | `invalid_input` |
| `cteKey.parse` | parse | `(value: string) -> string` | none | `invalid_input` |
| `cteKey.getInfo` | inspect | `(value: string) -> record<CteKeyInfo>` where `CteKeyInfo = { uf: string, yearMonth: string, issuer: string, model: string, series: string, number: string, emissionType: string, numericCode: string, checkDigit: string }` | none | `invalid_input`, `invalid_check_digit` |
| `cteKey.build` | build | `(fields: record<CteKeyInput>) -> string` where `CteKeyInput = { uf: string, yearMonth: string, issuer: string, model: string, series: string, number: string, emissionType: string, numericCode: string }` | none | `invalid_argument` |

## Normalisation

C-NORM-1 to C-NORM-8 apply. Separator: the ASCII space only (R2). Letters fold to upper case (R3) and fit only positions 7 to 18 (R4). Canonical form: 44 characters without spaces. Mask: groups of four.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `cteKey.R1` | After normalisation the value is exactly 44 characters | isValid, format, parse, getInfo | `cte-moc-400` §2.1.4 (tabela de campos: 2+4+14+2+3+9+1+8+1) | official | read |
| `cteKey.R2` | The only separator is the ASCII space. Any other character makes the value invalid | isValid, format, parse, getInfo | C-NORM-3, C-NORM-4 | convention | n/a |
| `cteKey.R3` | ASCII letters fold to upper case before any other check | isValid, format, parse, getInfo | C-NORM-5 | convention | n/a |
| `cteKey.R4` | Positions 1-6 and 19-44 are ASCII digits. Positions 7-18 are ASCII `A`-`Z` or `0`-`9`. Regex `[0-9]{6}[A-Z0-9]{12}[0-9]{26}` | isValid, format, parse, getInfo | `nfe-ntcj-2025-001` §5 (regex da chave) | official | read |
| `cteKey.R5` | The model (positions 21-22) is `57` (CT-e), `64` (GTV-e) or `67` (CT-e OS). A key of another model is not a CT-e key | all | `cte-moc-400` regra L03, p. 46 (Rejeição 236, modelo diferente de 57/67/64) | official | read |
| `cteKey.R6` | Check digit: take positions 1-43; map each character to its ASCII code minus 48; multiply from the rightmost position by weights 2, 3, … 9, then 2 again; s = Σ; r = s mod 11; dv = 0 if r < 2, else 11 − r. Position 44 must equal dv | isValid, getInfo, build | `cte-moc-400` §7.3; `nfe-ntcj-2025-001` §5 "Cálculo do DV da Chave de Acesso" | official | read |
| `cteKey.R7` | Fields by position: uf 1-2 (cUF); yearMonth 3-6 (AAMM); issuer 7-20; model 21-22; series 23-25; number 26-34; emissionType 35; numericCode 36-43; checkDigit 44 | getInfo, build | `cte-moc-400` §2.1.4 | official | read |
| `cteKey.R8` | `yearMonth` reads AAMM as year `20AA` and month `MM`, so `2607` gives `2026-07` | getInfo, build | `nfeKey.getInfo` | convention | n/a |
| `cteKey.R9` | `format` groups the 44 characters in fours, separated by one space | format | `nfeKey.format` | convention | n/a |
| `cteKey.R10` | `parse` returns the canonical form of a value that satisfies R1 to R5. It does not check R6 | parse | C-NORM-6, C-SIG-2 | convention | n/a |
| `cteKey.R11` | `build` joins the fields in the order of R7, pads `issuer`, `series` and `number` with zeros on the left and computes position 44 by R6. It checks the fields in this order: `uf`, `yearMonth`, `issuer`, `model`, `series`, `number`, `emissionType`, `numericCode`. All are text and required. A field that is missing or is not text raises `invalid_argument` with this rule. The fields are not trimmed, except `issuer`, which follows `cnpj`/`cpf` normalisation | build | C-ERR-3, C-SIG-12 | convention | n/a |
| `cteKey.R12` | In `build`, `uf` is one of the 27 two-digit IBGE state codes: 11, 12, 13, 14, 15, 16, 17, 21, 22, 23, 24, 25, 26, 27, 28, 29, 31, 32, 33, 35, 41, 42, 43, 50, 51, 52, 53 | build | `cte-moc-400` §7.4; regra L03, p. 46 (UF inválida) | official | read |
| `cteKey.R13` | In `build`, `yearMonth` is `YYYY-MM`, with a year from 2009 to 2099 and a month from 01 to 12. SEFAZ also refuses a year after the current one; `build` reads no clock (C-SIG-8), so the caller checks that | build | `cte-moc-400` regra L03, p. 46 (ano < 2009, mês 0 ou > 12) | official | read |
| `cteKey.R14` | In `build`, `issuer` is a CNPJ that `cnpj.isValid` accepts, or a CPF that `cpf.isValid` accepts, masked or not. A CPF takes 14 positions, with three zeros on the left, and is also accepted already in that form. The CNPJ is tried first. All zeros is refused | build | `cte-moc-400` §2.1.6 (CPF com zeros à esquerda); regra L03, p. 46 (CNPJ/CPF zerado ou inválido) | official | read |
| `cteKey.R15` | In `build`, `series` has 1 to 3 ASCII digits and `number` 1 to 9 ASCII digits, with or without zeros on the left. `number` cannot be zero | build | `cte-moc-400-anexo-i` campos serie e nCT (ER34, ER32); `cte-moc-400` regra L03, p. 46 (número zerado) | official | read |
| `cteKey.R16` | In `build`, `emissionType` is one of the emission types of the layout: in model 57: 1, 3, 4, 5, 7 or 8; in 64: 1, 2, 7 or 8; in 67: 1, 5, 7 or 8 | build | `cte-moc-400-anexo-i` campo tpEmis de cada modelo (D19, D27, D15) | official | read |
| `cteKey.R17` | In `build`, `numericCode` has exactly 8 ASCII digits. The issuer draws it: the function does not make one up | build | `cte-moc-400-anexo-i` campo cCT (ER41) | official | read |

Official example (§7.3): the first 43 characters `5206043300991100250655012000000780026730161` give s = 644, r = 644 mod 11 = 6 and dv = 5. The example has model 55, so it checks R6 and not R5. A CT-e example: `35260747300005000101570010000000011000000010`.

## Edge cases

- An NF-e key is invalid here even when its digit is right (R5).
- Empty text, a wrong length and more than 256 characters: invalid (R1).
- A hyphen or a dot instead of a space: invalid (R2).
- Remainder 0 or 1 gives digit 0 (R6).
- Issuer who is a person: the CPF has three zeros on the left, and `getInfo` returns the 14 characters (R7, R14).

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `"35260747300005000101570010000000011000000010"` | isValid | `true` | R1, R4, R5, R6 | derived |
| `"35260747300005000101570010000000011000000011"` | isValid | `false` | R6 | derived |
| `"35260712ABC34501DE35570010000000011100000005"` | isValid | `true` | R4, R6 | derived |
| `"35260700017286809725579200000000011100000009"` | isValid | `true` | R4, R6 | derived |
| `"3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"` | isValid | `true` | R2 | convention |
| `"35260747300005000101550010000000011000000013"` | isValid | `false` | R5 | derived |
| `"52060433009911002506550120000007800267301615"` | isValid | `false` | R5, R6 | derived |
| `"35260747300005000101580010000000011000000014"` | isValid | `false` | R5 | derived |
| `"35260747300005000101570010000000011000000010"` | format | `"3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"` | R1, R5, R9 | convention |
| `"3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"` | parse | `"35260747300005000101570010000000011000000010"` | R2, R10 | convention |
| `"35260747300005000101570010000000011000000011"` | parse | `"35260747300005000101570010000000011000000011"` | R10 | convention |
| `"35260747300005000101570010000000011000000010"` | getInfo | `{"uf": "35", "yearMonth": "2026-07", "issuer": "47300005000101", "model": "57", "series": "001", "number": "000000001", "emissionType": "1", "numericCode": "00000001", "checkDigit": "0"}` | R6, R7, R8 | derived |
| `"35260747300005000101570010000000011000000011"` | getInfo | `invalid_check_digit` | R6 | derived |
| `{"uf": "35", "yearMonth": "2026-07", "issuer": "47300005000101", "model": "57", "series": "001", "number": "000000001", "emissionType": "1", "numericCode": "00000001"}` | build | `"35260747300005000101570010000000011000000010"` | R6, R7, R8, R11 | derived |
| `{"uf": "35", "yearMonth": "2026-07", "issuer": "47300005000101", "model": "57", "series": "1", "number": "1", "emissionType": "1", "numericCode": "00000001"}` | build | `"35260747300005000101570010000000011000000010"` | R11, R15 | derived |
| `{"uf": "35", "yearMonth": "2026-07", "issuer": "172.868.097-25", "model": "57", "series": "920", "number": "000000001", "emissionType": "1", "numericCode": "10000000"}` | build | `"35260700017286809725579200000000011100000009"` | R14 | derived |

## Open points

1. **`isValid` only looks at length, alphabet, model and digit (DEC-400).** SEFAZ rule L03, p. 46 also refuses a bad UF, year, month, number, emission type and CNPJ or CPF. `build` applies those checks; `isValid` does not, to match `nfeKey` (DEC-103).
2. **CPF and series.** Annex I says to use series 920 to 969 for a person with a state registration, but no CT-e validation rule refuses another series. `build` does not compare the two fields (the MDF-e does refuse it: `mdfeKey.R18`).
