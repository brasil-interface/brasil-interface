# Pre-send NF-e checker (`nfeCheck`)

> Catalog (generated, do not edit): family `documents-and-keys` · `nfeCheck.check` (official, read), `nfeCheck.checkItem` (official, read), `nfeCheck.expectedTotal` (official, read)

> This PT-BR text is the normative one (C-DOC-1). It must carry the same rule ids as `rules.pt-br.md`. This English text is a translation.

## What it is

Pre-send validation over already-read NF-e fields (access key, issuer CNPJ, optional recipient CPF/CNPJ, the MOC 7.0 Anexo I W16-10 `vNF` total formula, and per-item NCM, CFOP, CST/CSOSN, and `quantity * unitPriceCents` checks), with no XML parser (DEC-451). Scope: covers MOC 7.0 Anexo I `W16-10`; the three W16-10 exceptions and NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS) are out of scope.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `nfe-moc-7-0-anexo-i-w16` | MOC 7.0 Anexo I — Rule W16-10 (NF-e Total) | 1 | W16-10 (Msg 610) | read | Downloaded from Portal Nacional da NF-e on 2026-12-29 |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfeCheck.expectedTotal` | convert | `(productsTotalCents: int, discountCents: int, icmsDesonCents: int, additionsCents: int) -> int` | none | `invalid_input` |
| `nfeCheck.check` | inspect | `(fields: record<NfeCheckInput>) -> list<string>` | none | none |
| `nfeCheck.checkItem` | inspect | `(fields: record<NfeCheckItemInput>) -> list<string>` | none | none |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `nfeCheck.R1` | All monetary amounts are non-negative integer cents (`>= 0`). In `expectedTotal`, any negative amount raises `invalid_input`; in `check`, it adds `"negative_amount"` | check, expectedTotal | `nfe-moc-7-0-anexo-i-w16`, W16-10 | convention | n/a |
| `nfeCheck.R2` | `expectedTotal` computes `vNF = productsTotalCents - discountCents - icmsDesonCents + additionsCents`, where `additionsCents = vST + vFCPST + vFrete + vSeg + vOutro + vII + vIPI + vIPIDevol + vServ` (MOC 7.0 Anexo I W16-10, Msg 610). Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP starting with 3, NT 2013/005 for `vICMSDeson`) or `W60` (`vNFTot` with IBS/CBS/IS from NT 2025.002) | check, expectedTotal | `nfe-moc-7-0-anexo-i-w16`, W16-10 | official | read |
| `nfeCheck.R3` | `check` validates `accessKey` via `nfeKey.isValid` (`"invalid_access_key"`), `issuerCnpj` via `cnpj.isValid` (`"invalid_issuer_cnpj"`), consistency between `accessKey` and `issuerCnpj` (`"issuer_key_mismatch"`), `recipientDocument` (when non-empty) via `cpf.isValid` or `cnpj.isValid` (`"invalid_recipient_document"`), negative amounts (`"negative_amount"`), and equality of `invoiceTotalCents` with R2 (`"total_mismatch"`), in this fixed order (DEC-451). A missing record raises `invalid_argument` (field `fields`). In Go, a nil record is read as an empty one (DEC-803) | check | `nfe-moc-7-0-anexo-i-w16`, W16-10 | official | read |
| `nfeCheck.R4` | `checkItem` validates `ncmCode` via `ncm.isValid` (`"invalid_ncm"`), `cfopCode` via `cfop.isValid` (`"invalid_cfop"`), `taxSituation` via `cst.isValid` or `csosn.isValid` (`"invalid_tax_situation"`), non-negative decimal `quantity` (`11v0-4`), non-negative decimal `unitPrice` (`11v0-10`), and `itemTotalCents >= 0` (`"invalid_amount"`), and `abs(roundHalfEven(quantity * unitPrice, 2) - itemTotalCents) <= 1` cent (R$ 0.01 tolerance of rule `I11-10` / footnote `(*4)`, Msg 629; `"item_total_mismatch"`), in this fixed order (DEC-451). A missing record raises `invalid_argument` (field `fields`). In Go, a nil record is read as an empty one (DEC-803) | checkItem | `nfe-moc-7-0-anexo-i-i11`, I11-10 (Msg 629, nota `(*4)`) | official | read |

## Edge cases

- Negative values in `expectedTotal` raise `invalid_input`.
- In `check`, an empty or whitespace-only `recipientDocument` is treated as omitted (no error).
- `"issuer_key_mismatch"` is only checked when both `accessKey` and `issuerCnpj` are valid.
