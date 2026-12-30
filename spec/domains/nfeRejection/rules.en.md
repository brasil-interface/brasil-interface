# NF-e status and rejection codes (`nfeRejection`)

> Catalog (generated, do not edit): family `tax-and-classification-tables` · `nfeRejection.get` (official, read), `nfeRejection.isValid` (official, read)

> This PT-BR text is the normative one (C-DOC-1). It must carry the same rule ids as `rules.pt-br.md`. This English text is a translation.

## What it is

Three- or four-digit `cStat` codes returned by SEFAZ when processing NF-e and NFC-e documents, from tables §4.4.1 (processing), §4.4.2 (rejections), and §4.4.3 (denials) of MOC 7.0 Anexo I (612 codes) plus 501 new codes from 23 in-force Notas Técnicas through 2026-12-24, including NT 2025.002 v1.62's 4-digit IBS/CBS/IS codes (1,113 unique codes total; DEC-450).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `nfe-moc-7-0-anexo-i` | MOC 7.0 Anexo I — Leiaute e Regras de Validação da NF-e e da NFC-e | 1 | §4.4.1-4.4.3 (pp. 143-153) | read | Downloaded from Portal Nacional da NF-e on 2026-12-29 |
| `nfe-nt-2025-002-v162` | Portal Nacional da NF-e — NT 2025.002 v1.62 (2026-12-24) and in-force post-MOC 7.0 NTs (`2014.001`–`2026.012`) | 1 | Validation rules (`1000`–`1405` and new 3-digit codes) | read | Downloaded from Portal Nacional da NF-e on 2026-12-30 |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfeRejection.get` | lookup | `(value: string) -> record or none` | none | none (C-NULL-1) |
| `nfeRejection.isValid` | predicate | `(value: string) -> bool` | none | none (returns `false`) |

A record is `{code, category, message, fix}`: the 3- or 4-digit code, the category (`processing`, `rejected`, or `denied`), the official message, and an optional `fix` hint. An unknown result (`false` from `isValid` or `none` from `get`) can also mean a newer SEFAZ code not yet in the bundled table or one of the 9 ambiguous 3-digit codes omitted due to cross-NT collisions (DEC-450).

## Normalisation

- C-NORM-1, C-NORM-2, C-NORM-3, C-NORM-4, C-NORM-7 and C-NORM-8 apply.
- Separators (C-NORM-3): the ASCII space at any position.
- Canonical form: three or four ASCII digits, for example `204` or `1000`.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `nfeRejection.R1` | A cStat code has three or four ASCII digits | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3; `nfe-nt-2025-002-v162` | official | read |
| `nfeRejection.R2` | A value is valid when, after R1, it is one of the 1,113 unique codes in MOC 7.0 Anexo I §4.4.1-4.4.3 and in-force NTs through 2026-12-24 (including NT 2025.002 v1.62; 9 ambiguous 3-digit collisions omitted; DEC-450) | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3; `nfe-nt-2025-002-v162` | official | read |
| `nfeRejection.R3` | `get` returns `code`, `category` (`processing`, `rejected`, or `denied`), `message` (official description from MOC 7.0 Anexo I or an in-force NT), and `fix` (actionable guidance derived from the official MOC 7.0 rule for common codes, or `none` for the rest). It returns `none` when R1 or R2 does not hold (C-NULL-1) | get | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | convention | n/a |

## Edge cases

- `""`: `isValid` is `false`. `get` returns none (C-NULL-1).
- `"100"`: valid (`processing`).
- `"204"`: valid (`rejected`).
- `"301"`: valid (`denied`).
- `"000"`: invalid.
- `" 204 "` and `"2 04"`: valid after normalisation.

## Examples

| Input | Function | Result | Rules | Case source kind | Source |
|---|---|---|---|---|---|
| `100` | get | `processing`, `Autorizado o uso da NF-e` | R1, R2, R3 | official | `nfe-moc-7-0-anexo-i`, §4.4.1 |
| `204` | get | `rejected`, `Rejeição: Duplicidade de NF-e [nRec:999999999999999]` | R1, R2, R3 | official | `nfe-moc-7-0-anexo-i`, §4.4.2 |
| `301` | get | `denied`, `Uso Denegado: Irregularidade fiscal do emitente` | R1, R2, R3 | official | `nfe-moc-7-0-anexo-i`, §4.4.3 |
| `000` | isValid | false | R2 | derived | not in tables |
