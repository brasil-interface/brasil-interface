# Códigos de status e rejeição da NF-e (`nfeRejection`)

> Catálogo (gerado, não editar): família `tax-and-classification-tables` · `nfeRejection.get` (official, read), `nfeRejection.isValid` (official, read)

> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Os códigos `cStat` de três ou quatro dígitos retornados pela SEFAZ no processamento de NF-e e NFC-e, conforme as tabelas §4.4.1 (processamento), §4.4.2 (rejeições) e §4.4.3 (denegações) do MOC 7.0 Anexo I (612 códigos) mais 501 códigos novos de 23 Notas Técnicas vigentes até 2026-12-24, incluindo os códigos de 4 dígitos de IBS/CBS/IS da NT 2025.002 v1.62 (1.113 códigos únicos no total; DEC-450).

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `nfe-moc-7-0-anexo-i` | MOC 7.0 Anexo I — Leiaute e Regras de Validação da NF-e e da NFC-e | 1 | §4.4.1-4.4.3 (pp. 143-153) | read | Baixado do Portal Nacional da NF-e em 2026-12-29 |
| `nfe-nt-2025-002-v162` | Portal Nacional da NF-e — NT 2025.002 v1.62 (2026-12-24) e NTs vigentes pós-MOC 7.0 (`2014.001`–`2026.012`) | 1 | Regras de validação (`1000`–`1405` e novos códigos de 3 dígitos) | read | Baixado do Portal Nacional da NF-e em 2026-12-30 |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfeRejection.get` | lookup | `(value: string) -> record or none` | nenhuma | nenhum (C-NULL-1) |
| `nfeRejection.isValid` | predicate | `(value: string) -> bool` | nenhuma | nenhum (retorna `false`) |

Um registro é `{code, category, message, fix}`: o código de três ou quatro dígitos, a categoria (`processing`, `rejected` ou `denied`), a mensagem oficial e a dica de correção (`fix`, opcional). Uma resposta desconhecida (`false` em `isValid` ou `none` em `get`) também pode indicar um código SEFAZ mais recente ainda não incluído na tabela ou um dos 9 códigos de 3 dígitos omitidos por colisão entre NTs (DEC-450).

## Normalização

- Aplicam-se C-NORM-1, C-NORM-2, C-NORM-3, C-NORM-4, C-NORM-7 e C-NORM-8.
- Separadores (C-NORM-3): o espaço ASCII em qualquer posição.
- Forma canônica: três ou quatro dígitos ASCII, por exemplo `204` ou `1000`.

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `nfeRejection.R1` | Um código cStat tem três ou quatro dígitos ASCII | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3; `nfe-nt-2025-002-v162` | official | read |
| `nfeRejection.R2` | Um valor é válido quando, depois de R1, é um dos 1.113 códigos únicos das tabelas §4.4.1-4.4.3 do MOC 7.0 Anexo I e NTs vigentes até 2026-12-24 (incluindo NT 2025.002 v1.62; 9 colisões ambíguas de 3 dígitos omitidas; DEC-450) | get, isValid | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3; `nfe-nt-2025-002-v162` | official | read |
| `nfeRejection.R3` | `get` devolve `code`, `category` (`processing`, `rejected` ou `denied`), `message` (descrição oficial do MOC 7.0 Anexo I ou NT vigente) e `fix` (orientação derivada da regra oficial do MOC 7.0 para os códigos mais comuns, ou `none` para os demais). Devolve `none` quando R1 ou R2 não valem (C-NULL-1) | get | `nfe-moc-7-0-anexo-i`, §4.4.1-4.4.3 | convention | n/a |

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
