# Códigos de status e rejeição da NF-e (`nfeRejection`)

> Catálogo (gerado, não editar): família `tax-and-classification-tables` · `nfeRejection.get` (official, read), `nfeRejection.isValid` (official, read)

> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Os códigos `cStat` de três dígitos retornados pela SEFAZ no processamento de NF-e e NFC-e, conforme as tabelas §4.4.1 (processamento), §4.4.2 (rejeições) e §4.4.3 (denegações) do MOC 7.0 Anexo I (612 códigos únicos, DEC-450).

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `nfe-moc-7-0-anexo-i` | MOC 7.0 Anexo I — Leiaute e Regras de Validação da NF-e e da NFC-e | 1 | §4.4.1-4.4.3 (pp. 143-153) | read | Baixado do Portal Nacional da NF-e em 2026-12-29 |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfeRejection.get` | lookup | `(value: string) -> record or none` | nenhuma | nenhum (C-NULL-1) |
| `nfeRejection.isValid` | predicate | `(value: string) -> bool` | nenhuma | nenhum (retorna `false`) |

Um registro é `{code, category, message, fix}`: o código de três dígitos, a categoria (`processing`, `rejected` ou `denied`), a mensagem oficial do MOC 7.0 Anexo I e a dica de correção (`fix`, opcional). Escopo: cobre apenas os 612 códigos de 3 dígitos do MOC 7.0 Anexo I; Notas Técnicas posteriores (incluindo os códigos de 4 dígitos `1000`–`1272` da NT 2025.002 para IBS/CBS/IS) ainda não estão incluídos (DEC-450).

## Normalização

- Aplicam-se C-NORM-1, C-NORM-2, C-NORM-3, C-NORM-4, C-NORM-7 e C-NORM-8.
- Separadores (C-NORM-3): o espaço ASCII em qualquer posição.
- Forma canônica: três dígitos ASCII, por exemplo `204`.

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `nfeRejection.R1` | Um código cStat tem três dígitos ASCII | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | official | read |
| `nfeRejection.R2` | Um valor é válido quando, depois de R1, é um dos 612 códigos únicos das tabelas §4.4.1, §4.4.2 e §4.4.3 do MOC 7.0 Anexo I (DEC-450) | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | official | read |
| `nfeRejection.R3` | `get` devolve `code`, `category` (`processing`, `rejected` ou `denied`), `message` (descrição oficial do MOC 7.0 Anexo I) e `fix` (orientação derivada da regra oficial do MOC 7.0 para os códigos mais comuns, ou `none` para os demais). Devolve `none` quando R1 ou R2 não valem (C-NULL-1) | get | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | convention | n/a |

## Casos de borda

- `""`: `isValid` é `false`. `get` não devolve nada (C-NULL-1).
- `"100"`: válido (`processing`).
- `"204"`: válido (`rejected`).
- `"301"`: válido (`denied`).
- `"000"`: inválido.
- `" 204 "` e `"2 04"`: válidos após normalização.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de fonte do caso | Fonte |
|---|---|---|---|---|---|
| `100` | get | `processing`, `Autorizado o uso da NF-e` | R1, R2, R3 | official | `nfe-moc-7-0-anexo-i`, §4.4.1 |
| `204` | get | `rejected`, `Rejeição: Duplicidade de NF-e [nRec:999999999999999]` | R1, R2, R3 | official | `nfe-moc-7-0-anexo-i`, §4.4.2 |
| `301` | get | `denied`, `Uso Denegado: Irregularidade fiscal do emitente` | R1, R2, R3 | official | `nfe-moc-7-0-anexo-i`, §4.4.3 |
| `000` | isValid | false | R2 | derived | não está nas tabelas |
