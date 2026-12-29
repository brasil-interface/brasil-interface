# Document scan (`documentScan`)

> Catalog (generated, do not edit): family `words-and-text` · `documentScan.find` (convention), `documentScan.mask` (official, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

A log, a test file or a message can carry the CPF or CNPJ of someone. `find` tells where they are and `mask` returns the text with them covered. Only what has the shape of the document and the right check digits counts. The search errs both ways: any 11-digit number has about 1 chance in 100 of passing as a CPF, and a document written in another form does not show. Use it as help, not as proof that a text is clean.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `lei-15321-2025` | Lei 15.321/2025 (LDO 2026) | 1 | art. 163 | read | CPF mask in published data, the same as `cpf.R8`. There is no official CNPJ mask |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `documentScan.find` | inspect | `(text: string) -> list<record<DocumentMatch>>` where `DocumentMatch = { type: string, value: string, start: int, end: int }` | none | `invalid_input` |
| `documentScan.mask` | convert | `(text: string) -> string` | none | `invalid_input` |

## Normalisation

The text is not trimmed or changed before the search. C-NORM-1 applies. R1 replaces the cap of C-NORM-8.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `documentScan.R1` | The text has up to 1,000,000 code points. More than that, or a value that is not text, raises `invalid_input`. Empty text is accepted | find, mask | C-NORM-1, C-NORM-8, DEC-402 | convention | n/a |
| `documentScan.R2` | A CPF candidate is 11 ASCII digits, with or without each separator of the mask `000.000.000-00` in its place. No other character fits inside, not even a space | find, mask | `cpf.format`, DEC-402 | convention | n/a |
| `documentScan.R3` | A CNPJ candidate is 12 ASCII letters or digits and 2 ASCII digits, with or without each separator of the mask `AA.AAA.AAA/AAAA-DD` in its place. A lower-case letter counts as upper case | find, mask | `cnpj.format`, C-NORM-5, DEC-402 | convention | n/a |
| `documentScan.R4` | The candidate cannot have an ASCII letter or digit right before or right after it. Any other character, or the start or end of the text, is a border | find, mask | DEC-402 | convention | n/a |
| `documentScan.R5` | The candidate counts when `cpf.isValid` or `cnpj.isValid` accepts it. A CNPJ of only zeros does not count | find, mask | `cpf.isValid`, `cnpj.isValid`, DEC-402 | convention | n/a |
| `documentScan.R6` | The search goes from left to right and tries CNPJ before CPF at each position. After a match it goes on from the end of the match. After a refused candidate it goes on from the position next to its start | find, mask | DEC-402 | convention | n/a |
| `documentScan.R7` | `find` returns the matches in text order: `type` is `cpf` or `cnpj`; `value` is the canonical form; `start` and `end` are positions in code points, counted from zero, and `end` is the position right after the last character. With no match the list is empty | find | C-NORM-6, C-NORM-8 | convention | n/a |
| `documentScan.R8` | `mask` replaces each CPF with `***.ddd.ddd-**`, with positions 4 to 9 in view, as `cpf.R8` does, even when it is written without a mask | mask | `lei-15321-2025` art. 163 | official | read |
| `documentScan.R9` | `mask` replaces each CNPJ with `**.***.***/****-**`, with no character in view | mask | DEC-403 | convention | n/a |
| `documentScan.R10` | The rest of the text comes back the same. What `mask` writes is not a candidate, so applying `mask` again changes nothing | mask | DEC-402 | convention | n/a |

## Edge cases

- A CPF with spaces between the groups: not found (R2).
- A CPF inside a longer number, such as an NF-e key: not found (R4).
- A CPF in a URL or after `_`: found (R4).
- An emoji before the document counts as one code point (R7). In Java, C#, JavaScript and Dart the native string position can differ.

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `"cpf 172.868.097-25, tel. 11 91234-5678"` | find | `[{"type": "cpf", "value": "17286809725", "start": 4, "end": 18}]` | R2, R7 | convention |
| `"cpf=17286809725&x=1"` | find | `[{"type": "cpf", "value": "17286809725", "start": 4, "end": 15}]` | R2 | convention |
| `"CNPJ 47.300.005/0001-01."` | find | `[{"type": "cnpj", "value": "47300005000101", "start": 5, "end": 23}]` | R3 | convention |
| `"12.ABC.345/01DE-35"` | find | `[{"type": "cnpj", "value": "12ABC34501DE35", "start": 0, "end": 18}]` | R3 | convention |
| `"172868097-25 47300005/0001-01"` | find | `[{"type": "cpf", "value": "17286809725", "start": 0, "end": 12}, {"type": "cnpj", "value": "47300005000101", "start": 13, "end": 29}]` | R2, R3, R7 | convention |
| `"47.300.005/0001-01 172.868.097-25 17286809725"` | find | `[{"type": "cnpj", "value": "47300005000101", "start": 0, "end": 18}, {"type": "cpf", "value": "17286809725", "start": 19, "end": 33}, {"type": "cpf", "value": "17286809725", "start": 34, "end": 45}]` | R7 | convention |
| `"😀 ação 17286809725"` | find | `[{"type": "cpf", "value": "17286809725", "start": 7, "end": 18}]` | R7 | convention |
| `"172.868.097-26"` | find | `[]` | R5 | convention |
| `"111.111.111-11 00000000000 00000000000000 00.000.000/0000-00"` | find | `[]` | R5 | convention |
| `"172868097251"` | find | `[]` | R4 | convention |
| `"/users/17286809725/"` | find | `[{"type": "cpf", "value": "17286809725", "start": 7, "end": 18}]` | R4 | convention |
| `"172 868 097 25"` | find | `[]` | R2 | convention |
| `"35260747300005000101550010000000011000000013"` | find | `[]` | R4 | convention |
| `"cpf 172.868.097-25, tel. 11 91234-5678"` | mask | `"cpf ***.868.097-**, tel. 11 91234-5678"` | R8 | derived |
| `"17286809725"` | mask | `"***.868.097-**"` | R8 | derived |
| `"CNPJ 47.300.005/0001-01."` | mask | `"CNPJ **.***.***/****-**."` | R9 | convention |
| `"172.868.097-26"` | mask | `"172.868.097-26"` | R5 | convention |
| `"***.868.097-** **.***.***/****-**"` | mask | `"***.868.097-** **.***.***/****-**"` | R10 | convention |

## Open points

1. **CNPJ mask (DEC-403).** No source defines one. The choice is to cover everything.
2. **CPF with spaces.** Accepting `172 868 097 25` would find more, and would also take more phone numbers and columns of figures for one.
