# Conferência pré-envio de NF-e (`nfeCheck`)

> Catálogo (gerado, não editar): família `documents-and-keys` · `nfeCheck.check` (official, read), `nfeCheck.checkItem` (official, read), `nfeCheck.expectedTotal` (official, read)

> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Conferência pré-envio de campos já lidos de uma NF-e (chave de acesso, CNPJ do emitente, CPF/CNPJ do destinatário, soma total `vNF` da regra W16-10 do MOC 7.0 Anexo I e conferência por item de NCM, CFOP, CST/CSOSN e `quantity * unitPriceCents`), sem parser XML (DEC-451). Escopo: cobre MOC 7.0 Anexo I `W16-10`; as três exceções de W16-10 e o novo campo `W60` (`vNFTot` com IBS/CBS/IS) da NT 2025.002 ficam fora de escopo.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `nfe-moc-7-0-anexo-i-w16` | MOC 7.0 Anexo I — Regra W16-10 (Total da NF-e) | 1 | W16-10 (Msg 610) | read | Baixado do Portal Nacional da NF-e em 2026-12-29 |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfeCheck.expectedTotal` | convert | `(productsTotalCents: int, discountCents: int, icmsDesonCents: int, additionsCents: int) -> int` | nenhuma | `invalid_input` |
| `nfeCheck.check` | inspect | `(fields: record<NfeCheckInput>) -> list<string>` | nenhuma | nenhum |
| `nfeCheck.checkItem` | inspect | `(fields: record<NfeCheckItemInput>) -> list<string>` | nenhuma | nenhum |

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `nfeCheck.R1` | Todos os valores monetários são inteiros em centavos e não negativos (`>= 0`). Em `expectedTotal`, valor negativo gera `invalid_input`; em `check`, inclui `"negative_amount"` | check, expectedTotal | `nfe-moc-7-0-anexo-i-w16`, W16-10 | convention | n/a |
| `nfeCheck.R2` | `expectedTotal` calcula `vNF = productsTotalCents - discountCents - icmsDesonCents + additionsCents`, onde `additionsCents = vST + vFCPST + vFrete + vSeg + vOutro + vII + vIPI + vIPIDevol + vServ` (MOC 7.0 Anexo I W16-10, Msg 610). Não aplica as três exceções oficiais de W16-10 (faturamento direto de veículos novos, importação com CFOP iniciado por 3, NT 2013/005 para `vICMSDeson`) nem `W60` (`vNFTot` com IBS/CBS/IS da NT 2025.002) | check, expectedTotal | `nfe-moc-7-0-anexo-i-w16`, W16-10 | official | read |
| `nfeCheck.R3` | `check` valida `accessKey` via `nfeKey.isValid` (`"invalid_access_key"`), `issuerCnpj` via `cnpj.isValid` (`"invalid_issuer_cnpj"`), consistência entre `accessKey` e `issuerCnpj` (`"issuer_key_mismatch"`), `recipientDocument` (quando não vazio) via `cpf.isValid` ou `cnpj.isValid` (`"invalid_recipient_document"`), valores negativos (`"negative_amount"`), e igualdade de `invoiceTotalCents` com R2 (`"total_mismatch"`), nesta ordem fixa (DEC-451). Um registro ausente gera `invalid_argument` (campo `fields`). Em Go, um registro nil é lido como vazio (DEC-803) | check | `nfe-moc-7-0-anexo-i-w16`, W16-10 | official | read |
| `nfeCheck.R4` | `checkItem` valida `ncmCode` via `ncm.isValid` (`"invalid_ncm"`), `cfopCode` via `cfop.isValid` (`"invalid_cfop"`), `taxSituation` via `cst.isValid` ou `csosn.isValid` (`"invalid_tax_situation"`), `quantity` (decimal não negativo `11v0-4`), `unitPrice` (decimal não negativo `11v0-10`) e `itemTotalCents >= 0` (`"invalid_amount"`), e `abs(roundHalfEven(quantity * unitPrice, 2) - itemTotalCents) <= 1` centavo (tolerância de R$ 0,01 da regra `I11-10` / nota `(*4)`, Msg 629; `"item_total_mismatch"`), nesta ordem fixa (DEC-451). Um registro ausente gera `invalid_argument` (campo `fields`). Em Go, um registro nil é lido como vazio (DEC-803) | checkItem | `nfe-moc-7-0-anexo-i-i11`, I11-10 (Msg 629, nota `(*4)`) | official | read |

## Casos de borda

- Valores negativos em `expectedTotal` geram `invalid_input`.
- Em `check`, `recipientDocument` vazio ou apenas espaços não gera erro.
- `"issuer_key_mismatch"` só é verificado quando `accessKey` e `issuerCnpj` são ambos válidos.
