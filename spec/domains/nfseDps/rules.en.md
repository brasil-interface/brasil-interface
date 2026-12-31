# National NFS-e DPS identifier (`nfseDps`)

> Catalog (generated, do not edit): family `documents-and-keys` · `nfseDps.buildId` (official, read), `nfseDps.isValidId` (official, read), `nfseDps.parseId` (official, read)

> This PT-BR text is the normative one (C-DOC-1). It must carry the same rule ids as `rules.pt-br.md`. This English text is a translation.

## What it is

Building, validating, and parsing the 45-character National Standard NFS-e DPS (Declaração de Prestação de Serviços) identifier (`TSIdDPS`), valid for both parallel production versions **v1.01** (numeric) and **v1.02** (alphanumeric CNPJ, strict superset of v1.01), with no XML parser or network calls (DEC-453).

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `nfse-xsd-v1-02` | Portal Nacional NFS-e — XSD Schemas v1.02 (`esquemas-xsd-v1.02-20261208.zip`) | 1 | `1.02/tiposSimples_v1.02.xsd` (`TSIdDPS`) | read | Downloaded from `gov.br/nfse` on 2026-12-29 |
| `nfse-xsd-v1-01` | Portal Nacional NFS-e — XSD Schemas v1.01 (`esquemas-xsd-v1.01-20260209.zip`) | 1 | `Schemas/1.01/tiposSimples_v1.01.xsd` (`TSIdDPS`) | read | Downloaded from `gov.br/nfse` on 2026-12-29 |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `nfseDps.isValidId` | predicate | `(value: string) -> bool` | none | none (returns `false`) |
| `nfseDps.parseId` | inspect | `(value: string) -> record<NfseDpsIdInfo>` | none | `invalid_input` |
| `nfseDps.buildId` | build | `(fields: record<NfseDpsIdInput>) -> string` | none | `invalid_input`, `invalid_argument` |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `nfseDps.R1` | After normalisation (ASCII spaces ignored, ASCII letters folded to uppercase), the DPS `Id` has exactly 45 characters matching the v1.02 `TSIdDPS` pattern: `"DPS"` + `cMun`(7 digits) + `tpInsc`(`"1"` with 11-digit CPF prefixed by `"000"`, or `"2"` with 14-char `[0-9A-Z]{14}` CNPJ) + `serie`(5 digits) + `nDPS`(15 digits) (DEC-453) | isValidId, parseId | `nfse-xsd-v1-02`, `TSIdDPS` | official | read |
| `nfseDps.R2` | `parseId` returns `{municipalityCode, inscType, insc, series, number}` for a valid `Id` (for `inscType = "1"`, `insc` is the 11-digit CPF without the `000` prefix); invalid values raise `invalid_input` | parseId | `nfse-xsd-v1-02`, `TSIdDPS` | official | read |
| `nfseDps.R3` | `buildId` requires 7-digit `municipalityCode`, `inscType` `"1"` (with 11-digit `insc`) or `"2"` (with 14-char `[0-9A-Z]{14}` `insc`; ASCII `a` to `z` are read as upper case), 1–5 digit `series` (left-padded with zeros to 5), and 1–15 digit `number` (left-padded with zeros to 15), returning the 45-char `Id`; otherwise raises `invalid_input` | buildId | `nfse-xsd-v1-02`, `TSIdDPS` | official | read |
