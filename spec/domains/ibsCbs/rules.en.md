# CBS and IBS calculation (`ibsCbs`)

> Catalog (generated, do not edit): family `tax-and-classification-tables` · `ibsCbs.calculate` (official, read), `ibsCbs.effectiveRate` (official, read)

> This PT-BR text is the normative one (C-DOC-1). It must carry the same rule ids as `rules.pt-br.md`. This English text is a translation.

## What it is

Regular-regime CBS (federal) and IBS (state and municipal) calculation under Brazil's tax reform (LC 214/2025), following the `HALF_EVEN` (ABNT NBR 5891) rounding policy of `ReceitaFederal/calculadora-rtc-regime-regular` (`ArredondamentoUtils.java`, DEC-452).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `rfb-calculadora-rtc` | Receita Federal — `calculadora-rtc-regime-regular` (`ArredondamentoUtils.java`, MIT licence) | 1 | `ArredondamentoUtils.java` (`MODO = HALF_EVEN`, scales 2 and 4) | read | Downloaded from official GitHub repo on 2026-12-29 |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `ibsCbs.effectiveRate` | convert | `(nominalRate: int, reductionRate: int) -> int` | none | `invalid_input` |
| `ibsCbs.calculate` | convert | `(baseCents: int, cbsRate: int, ibsUfRate: int, ibsMunRate: int, reductionRate: int) -> record<IbsCbsResult>` | none | `invalid_input` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `ibsCbs.R1` | `baseCents` is an integer `>= 0` and each rate/reduction is an integer in `0..1000000` (ten-thousandths of a percent: `9000` = `0.9000%`, `1000000` = `100.0000%`). Out-of-range values raise `invalid_input` | calculate, effectiveRate | `rfb-calculadora-rtc`, `ArredondamentoUtils.java` | convention | n/a |
| `ibsCbs.R2` | `effectiveRate` computes `roundHalfEven(nominalRate * (1000000 - reductionRate), 1000000)` using `HALF_EVEN` (ABNT NBR 5891) rounding | calculate, effectiveRate | `rfb-calculadora-rtc`, `ArredondamentoUtils.java` | official | read |
| `ibsCbs.R3` | `calculate` applies R2 to `cbsRate`, `ibsUfRate`, and `ibsMunRate`, computes each tax as `roundHalfEven(baseCents * effective, 1000000)`, and sums the published amounts: `ibsTotalCents = ibsUfCents + ibsMunCents` and `totalCents = cbsCents + ibsTotalCents` (DEC-452) | calculate | `rfb-calculadora-rtc`, `ArredondamentoUtils.java` | official | read |
