# CNES health facility types (`cnesType`)

> Catalog (generated, do not edit): family `tax-and-classification-tables` · `cnesType.get` (official, read), `cnesType.isValid` (official, read), `cnesType.list` (official, read)

> This PT-BR text is the normative one (C-DOC-1). It must carry the same rule ids as `rules.pt-br.md`. This English text is a translation.

## What it is

The 39 CNES (Cadastro Nacional de Estabelecimentos de Saúde) health facility type codes published by the Ministério da Saúde Open Data API at `/cnes/tipounidades` (DEC-750). The table contains only classification codes and descriptions, with zero personal data. The `/cnes/estabelecimentos` endpoint is excluded because of personal data risk for solo practices (`codigo_tipo_unidade: 22`, Consultório Isolado) registered as Pessoa Física.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `ms-cnes-tipounidades` | Ministério da Saúde Open Data API — CNES Tipos de Unidade | 1 | `/cnes/tipounidades` (`tipos_unidade`, 39 records) | read | Fetched on 2026-12-30. Federal open public data (LAI Law 12.527/2011, Decree 8.777/2016). No licence stated in the response |

Data: no licence stated in the API response (DEC-133, DEC-750). dataVersion: `2026-12-30`, the snapshot date (DEC-132). Credited to Ministério da Saúde in the root `NOTICE`.

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `cnesType.isValid` | predicate | `(value: string) -> bool` | none | none (returns `false`) |
| `cnesType.get` | lookup | `(value: string) -> record or none` | none | none (C-NULL-1) |
| `cnesType.list` | list | `() -> list<record>` | none | none |

A `CnesTypeInfo` record is `{code, description}`: the canonical 2-digit zero-padded ASCII code (`"01"` to `"85"`) and the verbatim `descricao_tipo_unidade` string.

## Normalisation

- C-NORM-1, C-NORM-2, C-NORM-4, C-NORM-7 and C-NORM-8 apply.
- Separators (C-NORM-3): none. Only leading and trailing whitespace is trimmed (C-NORM-2).
- Padding (C-NORM-7, DEC-750): 1-digit ASCII values are left-zero-padded to 2 digits (`"1"` -> `"01"`, `"7"` -> `"07"`), aligning the API's integer `codigo_tipo_unidade` with CNES's 2-digit display format.
- Canonical form: two ASCII digits, for example `"01"`, `"22"`, `"73"`.
- Display mask: none. There is no `format`.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `cnesType.R1` | After rejecting non-strings (C-NORM-1), rejecting inputs longer than 256 code points before trim (C-NORM-8), and trimming leading and trailing whitespace (C-NORM-2), a CNES facility type code has 1 or 2 ASCII digits (C-NORM-4). A 1-digit value is left-zero-padded to 2 digits (e.g. `"1"` -> `"01"`; DEC-750) | get, isValid | `ms-cnes-tipounidades`, `tipos_unidade[].codigo_tipo_unidade` | official | read |
| `cnesType.R2` | A value is valid when, after R1, it is one of the 39 two-digit codes in `data.cnesType` (`spec/data/cnesType.json`), from `"01"` to `"85"` (DEC-750) | get, isValid, list | `ms-cnes-tipounidades`, `/cnes/tipounidades` (39 records) | official | read |
| `cnesType.R3` | `get` returns `{code, description}` with the canonical 2-digit code and the verbatim `descricao_tipo_unidade`. It returns `none` when R1 or R2 does not hold (C-NULL-1) | get | `ms-cnes-tipounidades`, `tipos_unidade[].descricao_tipo_unidade` | convention | n/a |
| `cnesType.R4` | `list()` returns all 39 `CnesTypeInfo` records from `data.cnesType` in ascending `code` order (`"01"` to `"85"`). Never empty (C-NULL-2) | list | `ms-cnes-tipounidades`, `/cnes/tipounidades` (39 records) | convention | n/a |

## Edge cases

- `""` and `"   "`: `isValid` is `false`; `get` returns `none`.
- `"1"` and `"01"`: both valid; `get` returns `{code: "01", description: "POSTO DE SAUDE"}`.
- `" 73 "`: valid after trim; `get` returns `{code: "73", description: "PRONTO ATENDIMENTO"}`.
- `"00"`, `"03"`, `"99"`, and `"3"`: `isValid` is `false`; `get` returns `none`.
- `"0 1"`, `"001"`, and `"1a"`: `isValid` is `false`; `get` returns `none`.
- `"０１"` and `"٠١"` (non-ASCII digits): `isValid` is `false`; `get` returns `none`.
- Longer than 256 code points before trim: `isValid` is `false`; `get` returns `none`.

## Examples

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `01` | isValid | true | R1, R2 | official | `ms-cnes-tipounidades`, `codigo_tipo_unidade: 1` |
| `7` | get | `{code: "07", description: "HOSPITAL ESPECIALIZADO"}` | R1, R2, R3 | official | `ms-cnes-tipounidades`, `codigo_tipo_unidade: 7` |
| `03` | isValid | false | R2 | derived | not in table |
| `(no args)` | list | 39 records, `"01"` to `"85"` | R2, R4 | official | `ms-cnes-tipounidades`, `/cnes/tipounidades` |

## Open points

1. **Snapshot.** The table is a snapshot from 2026-12-30. Codes added or changed later by Ministério da Saúde are not reflected.
2. **Licence.** The API response states no explicit licence; the data is treated as federal open public data with credit in the root `NOTICE` (DEC-750).
