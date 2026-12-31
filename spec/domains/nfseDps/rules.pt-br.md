# Identificador de DPS da NFS-e Nacional (`nfseDps`)

> Catálogo (gerado, não editar): família `documents-and-keys` · `nfseDps.buildId` (official, read), `nfseDps.isValidId` (official, read), `nfseDps.parseId` (official, read)

> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Montagem, validação e leitura do identificador `Id` de 45 caracteres da DPS (Declaração de Prestação de Serviços) do Padrão Nacional da NFS-e (`TSIdDPS`), válido para as versões de produção **v1.01** (numérica) e **v1.02** (CNPJ alfanumérico, superconjunto estrito da v1.01), sem parser XML nem chamadas de rede (DEC-453).

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `nfse-xsd-v1-02` | Portal Nacional NFS-e — Esquemas XSD v1.02 (`esquemas-xsd-v1.02-20261208.zip`) | 1 | `1.02/tiposSimples_v1.02.xsd` (`TSIdDPS`) | read | Baixado de `gov.br/nfse` em 2026-12-29 |
| `nfse-xsd-v1-01` | Portal Nacional NFS-e — Esquemas XSD v1.01 (`esquemas-xsd-v1.01-20260209.zip`) | 1 | `Schemas/1.01/tiposSimples_v1.01.xsd` (`TSIdDPS`) | read | Baixado de `gov.br/nfse` em 2026-12-29 |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfseDps.isValidId` | predicate | `(value: string) -> bool` | nenhuma | nenhum (retorna `false`) |
| `nfseDps.parseId` | inspect | `(value: string) -> record<NfseDpsIdInfo>` | nenhuma | `invalid_input` |
| `nfseDps.buildId` | build | `(fields: record<NfseDpsIdInput>) -> string` | nenhuma | `invalid_input`, `invalid_argument` |

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `nfseDps.R1` | Após normalização (espaços ASCII ignorados, letras ASCII em maiúsculas), o `Id` da DPS tem exatamente 45 caracteres seguindo o padrão `TSIdDPS` da v1.02: `"DPS"` + `cMun`(7 dígitos) + `tpInsc`(`"1"` com CPF de 11 dígitos precedido por `"000"`, ou `"2"` com CNPJ de 14 caracteres `[0-9A-Z]{14}`) + `serie`(5 dígitos) + `nDPS`(15 dígitos) (DEC-453) | isValidId, parseId | `nfse-xsd-v1-02`, `TSIdDPS` | official | read |
| `nfseDps.R2` | `parseId` devolve `{municipalityCode, inscType, insc, series, number}` de um `Id` válido (para `inscType = "1"`, `insc` tem os 11 dígitos do CPF sem o prefixo `000`); valor inválido gera `invalid_input` | parseId | `nfse-xsd-v1-02`, `TSIdDPS` | official | read |
| `nfseDps.R3` | `buildId` exige `municipalityCode` com 7 dígitos, `inscType` `"1"` (com `insc` de 11 dígitos) ou `"2"` (com `insc` de 14 caracteres `[0-9A-Z]{14}`; letras ASCII de `a` a `z` são lidas como maiúsculas), `series` de 1 a 5 dígitos (completada com zeros à esquerda para 5) e `number` de 1 a 15 dígitos (completado com zeros à esquerda para 15), devolvendo o `Id` de 45 caracteres; fora disso gera `invalid_input` | buildId | `nfse-xsd-v1-02`, `TSIdDPS` | official | read |
