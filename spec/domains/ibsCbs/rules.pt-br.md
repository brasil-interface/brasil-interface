# Cálculo de CBS e IBS (`ibsCbs`)

> Catálogo (gerado, não editar): família `tax-and-classification-tables` · `ibsCbs.calculate` (official, read), `ibsCbs.effectiveRate` (official, read)

> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Cálculo de CBS (federal) e IBS (estadual e municipal) no regime regular da Reforma Tributária (LC 214/2025), seguindo a política numérica `HALF_EVEN` (ABNT NBR 5891) de `ReceitaFederal/calculadora-rtc-regime-regular` (`ArredondamentoUtils.java`, DEC-452).

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `rfb-calculadora-rtc` | Receita Federal — `calculadora-rtc-regime-regular` (`ArredondamentoUtils.java`, licença MIT) | 1 | `ArredondamentoUtils.java` (`MODO = HALF_EVEN`, escalas 2 e 4) | read | Baixado do GitHub oficial em 2026-12-29 |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `ibsCbs.effectiveRate` | convert | `(nominalRate: int, reductionRate: int) -> int` | nenhuma | `invalid_input` |
| `ibsCbs.calculate` | convert | `(baseCents: int, cbsRate: int, ibsUfRate: int, ibsMunRate: int, reductionRate: int) -> record<IbsCbsResult>` | nenhuma | `invalid_input` |

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `ibsCbs.R1` | `baseCents` é um inteiro `>= 0` e cada alíquota/redução é um inteiro em `0..1000000` (décimos de milésimo de ponto percentual: `9000` = `0,9000%`, `1000000` = `100,0000%`). Fora dessa faixa gera `invalid_input` | calculate, effectiveRate | `rfb-calculadora-rtc`, `ArredondamentoUtils.java` | convention | n/a |
| `ibsCbs.R2` | `effectiveRate` calcula `roundHalfEven(nominalRate * (1000000 - reductionRate), 1000000)` usando arredondamento `HALF_EVEN` (ABNT NBR 5891) | calculate, effectiveRate | `rfb-calculadora-rtc`, `ArredondamentoUtils.java` | official | read |
| `ibsCbs.R3` | `calculate` aplica R2 a `cbsRate`, `ibsUfRate` e `ibsMunRate`, calcula cada tributo como `roundHalfEven(baseCents * efetiva, 1000000)` e soma os valores publicados: `ibsTotalCents = ibsUfCents + ibsMunCents` e `totalCents = cbsCents + ibsTotalCents` (DEC-452) | calculate | `rfb-calculadora-rtc`, `ArredondamentoUtils.java` | official | read |
