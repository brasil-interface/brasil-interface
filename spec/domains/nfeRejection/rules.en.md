# NF-e status and rejection codes (`nfeRejection`)

> Catalog (generated, do not edit): family `tax-and-classification-tables` · `nfeRejection.get` (official, read), `nfeRejection.isValid` (official, read)

> This PT-BR text is the normative one (C-DOC-1). It must carry the same rule ids as `rules.pt-br.md`. This English text is a translation.

## What it is

Three-digit `cStat` codes returned by SEFAZ when processing NF-e and NFC-e documents, from tables §4.4.1 (processing), §4.4.2 (rejections), and §4.4.3 (denials) of MOC 7.0 Anexo I (612 unique codes, DEC-450).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `nfe-moc-7-0-anexo-i` | MOC 7.0 Anexo I — Leiaute e Regras de Validação da NF-e e da NFC-e | 1 | §4.4.1-4.4.3 (pp. 143-153) | read | Downloaded from Portal Nacional da NF-e on 2026-12-29 |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfeRejection.get` | lookup | `(value: string) -> record or none` | none | none (C-NULL-1) |
| `nfeRejection.isValid` | predicate | `(value: string) -> bool` | none | none (returns `false`) |

A record is `{code, category, message, fix}`: the three-digit code, the category (`processing`, `rejected`, or `denied`), the official message from MOC 7.0 Anexo I, and an optional `fix` hint. Scope: covers only the 612 three-digit codes of MOC 7.0 Anexo I; post-MOC 7.0 Notas Técnicas (including NT 2025.002's 4-digit codes `1000`–`1272` for IBS/CBS/IS) are not yet included (DEC-450).

## Normalisation

- C-NORM-1, C-NORM-2, C-NORM-3, C-NORM-4, C-NORM-7 and C-NORM-8 apply.
- Separators (C-NORM-3): the ASCII space at any position.
- Canonical form: three ASCII digits, for example `204`.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `nfeRejection.R1` | A cStat code has three ASCII digits | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | official | read |
| `nfeRejection.R2` | A value is valid when, after R1, it is one of the 612 unique codes in tables §4.4.1, §4.4.2 and §4.4.3 of MOC 7.0 Anexo I (DEC-450) | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | official | read |
| `nfeRejection.R3` | `get` returns `code`, `category` (`processing`, `rejected`, or `denied`), `message` (official description from MOC 7.0 Anexo I), and `fix` (actionable guidance derived from the official MOC 7.0 rule for common codes, or `none` for the rest). It returns `none` when R1 or R2 does not hold (C-NULL-1) | get | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | convention | n/a |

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
