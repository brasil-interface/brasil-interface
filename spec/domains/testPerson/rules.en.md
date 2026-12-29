# Test person (`testPerson`)

> Catalog (generated, do not edit): family `check-digit-documents` · `testPerson.fromSeed` (official, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

Creates an invented person, with a name, birth date, CPF, phone and address that fit each other. The same seed gives the same person in the ten languages, so a test can repeat it. Test data only: the data is invented, but the CPF and the phone are valid in form and can match those of someone. Never send a message to them or look them up in a register.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `ibge-nomes-2022` | IBGE, Names in Brazil, 2022 census | 1 | national ranking: F names, M names, surnames; first 30 | read | Most common names, without accents, as the IBGE prints them |
| `rfb-folheto-cpf` | Receita Federal, CPF leaflet | 1 | Regiões Fiscais | read | The ninth digit is the fiscal region of the home; São Paulo is 8 |
| `rfb-composicao` | Receita Federal, structure | 1 | Superintendências Regionais | read | States of each fiscal region |
| `ietf-rfc2606` | RFC 2606 | 1 | section 3 | read | `example.com` is reserved and is nobody's mail domain |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `testPerson.fromSeed` | convert | `(seed: int) -> record<FakePerson>` where `FakePerson = { name: string, sex: string, birthDate: date, motherName: string, cpf: string, email: string, phone: string, street: string, number: string, neighborhood: string, city: string, municipalityCode: string, uf: string, cep: string }` | none | `invalid_input` |

## Normalisation

There is no text input.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `testPerson.R1` | `seed` is a whole number from 1 to 2147483646. Any other value raises `invalid_input` | fromSeed | DEC-409 | convention | n/a |
| `testPerson.R2` | The draws come from a fixed generator. The state starts at `seed`. Each step does `state = state × 48271 mod 2147483647`, and `draw(n)` takes one step and returns `state mod n`. Two steps are thrown away before the first draw. The rules below draw in the order they are written | fromSeed | DEC-409 | convention | n/a |
| `testPerson.R3` | The table `names` has the 30 most common female names, male names and surnames of the 2022 census, in the IBGE order, without accents | fromSeed | `ibge-nomes-2022` ranking nacional | official | read |
| `testPerson.R4` | `sex` is `F` when `draw(2)` is 0, else `M`. The first name is item `draw(30)` of the list of that sex. The surname of the mother is item `i = draw(30)`, and the last one is item `(i + 1 + draw(29)) mod 30`, always another. `name` joins the three in that order. `motherName` is item `draw(30)` of the female names and the surname `i` | fromSeed | DEC-410 | convention | n/a |
| `testPerson.R5` | `birthDate` has the year `1950 + draw(55)`, the month `1 + draw(12)` and the day `1 + draw(28)`: an adult, on a day every month has | fromSeed | DEC-410 | convention | n/a |
| `testPerson.R6` | The place is row `draw(27)` of the table `places`: `uf`, the capital in `city`, the IBGE code in `municipalityCode`, the area code, the widest settled CEP range of the UF and the fiscal region. The rows follow the order of `state.list` | fromSeed | `state.R1`, `municipality.R8`, `areaCode.R2`, `cep.R19` | convention | n/a |
| `testPerson.R7` | The ninth digit of `cpf` is the fiscal region of the UF. The first is `k = draw(9)`, plus 1 when `k` is the region or more: so the digits are never all the same. The second to the eighth are `draw(10000000)` as 7 digits, with zeros on the left. The last two follow `cpf.R3` and `cpf.R4` | fromSeed | `rfb-folheto-cpf` Regiões Fiscais; `rfb-composicao` Superintendências Regionais | official | read |
| `testPerson.R8` | `phone` is the area code, `9` and `draw(100000000)` as 8 digits, with zeros on the left: a mobile in the canonical form of `phone.parse` | fromSeed | `phone.R4` | convention | n/a |
| `testPerson.R9` | `cep` is the start of the range plus `draw(size of the range)`, as 8 digits. `number` is `1 + draw(9999)`, as text. `street` is always `Rua de Teste` and `neighborhood` is `Bairro de Teste`. The CEP belongs to the UF, but may not belong to the capital, or exist | fromSeed | `cep.R19`, DEC-410 | convention | n/a |
| `testPerson.R10` | `email` is the first name, the last surname and the seed, in lower case with a point between them, at `example.com`, a reserved domain | fromSeed | `ietf-rfc2606` section 3 | official | read |
| `testPerson.R11` | The person is invented and is for tests only. A name, a CPF or a phone can match that of a real person | fromSeed | C-SIG-5 | convention | n/a |

## Edge cases

- The same seed gives the same person in any version of the library with the same `specVersion`. A change in the tables changes the people and goes in the release notes.
- Neighbouring seeds give different people, so `1`, `2`, `3` work for a list.
- The distribution does not copy the country: each UF comes up equally often.

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `1` | fromSeed | `{"name": "Fernanda Santos Vieira", "sex": "F", "birthDate": "1955-12-12", "motherName": "Alice Santos", "cpf": "30328747262", "email": "fernanda.vieira.1@example.com", "phone": "68938531149", "street": "Rua de Teste", "number": "4240", "neighborhood": "Bairro de Teste", "city": "Rio Branco", "municipalityCode": "1200401", "uf": "AC", "cep": "69947913"}` | R2, R3, R4, R10, R11 | derived |
| `2` | fromSeed | `{"name": "Luiz Goncalves Alves", "sex": "M", "birthDate": "1960-11-08", "motherName": "Bruna Goncalves", "cpf": "43173847288", "email": "luiz.alves.2@example.com", "phone": "92929578651", "street": "Rua de Teste", "number": "63", "neighborhood": "Bairro de Teste", "city": "Manaus", "municipalityCode": "1302603", "uf": "AM", "cep": "69868179"}` | R2, R5 | derived |
| `2147483646` | fromSeed | `{"name": "Jose Lima Rocha", "sex": "M", "birthDate": "1957-09-05", "motherName": "Helena Lima", "cpf": "97154900342", "email": "jose.rocha.2147483646@example.com", "phone": "85908952498", "street": "Rua de Teste", "number": "4178", "neighborhood": "Bairro de Teste", "city": "Fortaleza", "municipalityCode": "2304400", "uf": "CE", "cep": "60976734"}` | R1, R2 | derived |
| `0` | fromSeed | `invalid_input` | R1 | convention |

## Open points

1. **A phone nobody owns.** No source read reserves Brazilian numbers for tests or fiction, like `555-01xx` in the United States. If Anatel reserves some, R8 will use them.
2. **RG, voter id and other documents.** Left out: the generators of each area already make them.
