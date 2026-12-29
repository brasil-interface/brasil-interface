# Pix charge (`pixCharge`)

> Catalog (generated, do not edit): family `payments` · `pixCharge.buildDue` (official, read), `pixCharge.buildImmediate` (official, read), `pixCharge.getLastPaymentDate` (official, read), `pixCharge.isValidTxid` (official, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

Builds the JSON body that creates a charge in the Pix API, the same at every PSP (bank or payment institution). The library checks the fields before you send them. It sends nothing: the address, the certificate and the credentials come from the contract with the PSP, and your HTTP client sends the request. Immediate: `PUT /cob/{txid}` or `POST /cob`. With a due date: `PUT /cobv/{txid}`.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `bcb-pix-api` | BCB, Pix API 2.11.0, OpenAPI specification | 1 | Cob, CobV; schemas; error types | read | Official repository bacen/pix-api, commit ad1361cb |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `pixCharge.isValidTxid` | predicate | `(value: string) -> bool` | none | none |
| `pixCharge.buildImmediate` | build | `(fields: record<ImmediateChargeInput>) -> string` where `ImmediateChargeInput = { receiver: string, amount: decimal, payerTaxId: optional<string>, payerName: optional<string>, expiration: optional<string>, message: optional<string> }` | none | `invalid_argument` |
| `pixCharge.buildDue` | build | `(fields: record<DueChargeInput>) -> string` where `DueChargeInput = { receiver: string, amount: decimal, dueDate: date, payerTaxId: string, payerName: string, validityDays: optional<string>, fineType: optional<string>, fineValue: optional<decimal>, interestType: optional<string>, interestValue: optional<decimal>, rebateType: optional<string>, rebateValue: optional<decimal>, discountType: optional<string>, discountValue: optional<decimal>, discountDate: optional<date>, message: optional<string> }` | none | `invalid_argument` |
| `pixCharge.getLastPaymentDate` | calendar | `(dueDate: date, validityDays: int, closedDays: list<date>, options?) -> date` | `uf: uf = null` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |

## Normalisation

`value`, `receiver` and `payerTaxId` are trimmed (C-NORM-2). The other fields are used as they come.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `pixCharge.R1` | The txid of a charge has 26 to 35 letters (A to Z, a to z) and digits, with no accent or separator. Upper and lower case differ. Spaces at the ends are trimmed (C-NORM-2) | isValidTxid | `bcb-pix-api` schemas TxId | official | read |
| `pixCharge.R2` | `payerName` and `message` have no control character (U+0000 to U+001F, U+007F to U+009F) | buildImmediate, buildDue | DEC-413 | convention | n/a |
| `pixCharge.R3` | The result is the JSON body of the request, with no spaces and the fields in the order of the examples: `calendario`, `devedor`, `valor`, `chave`, `solicitacaoPagador`. In text, only `"` and `\` take a `\` before them. An optional field that is absent or `null` is left out. A required field that is absent, `null` or not text raises `invalid_argument`. With more than one wrong field, the error is of the first one in the order of the type; where the type of the language requires the field, an absent one can come first | buildImmediate, buildDue | DEC-413 | convention | n/a |
| `pixCharge.R4` | `receiver` is the Pix key that receives, one that `pixKey.isValid` accepts, and goes to `chave` without the spaces at the ends | buildImmediate, buildDue | `bcb-pix-api` schemas CobBase.chave | official | read |
| `pixCharge.R5` | `amount` is above zero, 1 to 10 digits with no leading zero and, if any, a point and one or two places. It goes to `valor.original` with two places | buildImmediate, buildDue | `bcb-pix-api` schemas CobValor.original; erros CobOperacaoInvalida | official | read |
| `pixCharge.R6` | `payerTaxId` is a CPF or CNPJ that `cpf.isValid` or `cnpj.isValid` accepts, masked or not. It goes to `devedor.cpf` or `devedor.cnpj` without the mask | buildImmediate, buildDue | `bcb-pix-api` schemas PessoaFisica, PessoaJuridica | official | read |
| `pixCharge.R7` | `payerName` has 1 to 200 characters. In an immediate charge, `payerTaxId` and `payerName` come together or not at all. | buildImmediate, buildDue | `bcb-pix-api` schemas PessoaFisica, PessoaJuridica | official | read |
| `pixCharge.R8` | `expiration` is the time to live in seconds, in digits, from 1 to 2147483647. Without it, it is 86400 (one day) | buildImmediate | `bcb-pix-api` schemas CobExpiracao; erros CobOperacaoInvalida | official | read |
| `pixCharge.R9` | `message` is the text shown to the payer, 1 to 140 characters. It goes to `solicitacaoPagador` | buildImmediate, buildDue | `bcb-pix-api` schemas CobBase.solicitacaoPagador | official | read |
| `pixCharge.R10` | `dueDate` is a day that exists, `YYYY-MM-DD`. The function has no clock: the PSP refuses a date before the creation | buildDue | `bcb-pix-api` schemas CobDataDeVencimento | official | read |
| `pixCharge.R11` | `validityDays` is for how many calendar days after the due date it can be paid, in digits, from 0 to 9999. Without it, it is 30. The cap is ours (DEC-413) | buildDue | `bcb-pix-api` schemas CobDataDeVencimento.validadeAposVencimento | official | read |
| `pixCharge.R12` | `fineType` and `fineValue` are the fine and come together: `1` fixed amount, `2` percent. Every value has the form of R5 and is above zero | buildDue | `bcb-pix-api` schemas CobVValor.multa | official | read |
| `pixCharge.R13` | `interestType` and `interestValue` are the interest and come together. In calendar days: `1` amount per day, `2` percent per day, `3` per month, `4` per year. In business days: `5`, `6`, `7` and `8`, in the same order | buildDue | `bcb-pix-api` schemas CobVValor.juros | official | read |
| `pixCharge.R14` | `rebateType` and `rebateValue` are the rebate and come together: `1` fixed amount, below `amount`; `2` percent, below 100 | buildDue | `bcb-pix-api` schemas CobVValor.abatimento; erros CobVOperacaoInvalida | official | read |
| `pixCharge.R15` | `discountType` and `discountValue` are the discount and come together: `1` fixed amount and `2` percent, until `discountDate`; for each day of early payment, `3` amount per calendar day, `4` amount per business day, `5` percent per calendar day, `6` percent per business day. The amount is below `amount`, and the percent below 100. `discountDate` exists only with `1` and `2`, where it is required, and is not after `dueDate` | buildDue | `bcb-pix-api` schemas CobVValor.desconto; erros CobVOperacaoInvalida | official | read |
| `pixCharge.R16` | A due date that is not a business day moves to the next one. `validityDays` calendar days are counted from it, and if the last is not a business day, the next one that is counts. The charge can be paid until that day, included | getLastPaymentDate | `bcb-pix-api` schemas CobDataDeVencimento.validadeAposVencimento, exemplos A a G | official | read |
| `pixCharge.R17` | A business day is that of `date.isBusinessDay` where the payer is: `uf` adds the holidays of the state, and `closedDays` those the library does not know, such as those of the city. Each item is a day that exists; a value that is not a list, or a wrong item, raises `invalid_argument`. An unknown UF raises `invalid_argument`, and a UF with a holiday on hold, `unsupported` | getLastPaymentDate | `date.isBusinessDay`, DEC-405 | convention | n/a |
| `pixCharge.R18` | `dueDate` is a day that exists, otherwise it raises `invalid_input`. `validityDays` is a whole number, 0 or more, otherwise it raises `invalid_argument` | getLastPaymentDate | C-SIG-10 | convention | n/a |
| `pixCharge.R19` | A last day after 9999-12-31 raises `out_of_range` | getLastPaymentDate | C-SIG-10 | convention | n/a |

## Edge cases

- To create a txid, a UUID without the hyphens will do: 32 letters and digits. It is unique per CPF or CNPJ of the receiver.
- To revise or cancel: `PATCH` to the same address, only with the fields that change. To cancel, the body is `{"status":"REMOVIDA_PELO_USUARIO_RECEBEDOR"}`.
- The official example writes `modalidade` as text. The schema says integer, and that is what the function writes.
- The CNPJ of some official examples has a wrong check digit. The cases use others.

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `"fc9a4366ff3d4964b5dbc6c91a8722d3"` | isValidTxid | `true` | R1 | derived |
| `{"receiver": "cobranca@example.com", "amount": "37.00", "payerTaxId": "12345678000195", "payerName": "Empresa de Serviços SA", "expiration": "3600", "message": "Serviço realizado."}` | buildImmediate | `"{\"calendario\":{\"expiracao\":3600},\"devedor\":{\"cnpj\":\"12345678000195\",\"nome\":\"Empresa de Serviços SA\"},\"valor\":{\"original\":\"37.00\"},\"chave\":\"cobranca@example.com\",\"solicitacaoPagador\":\"Serviço realizado.\"}"` | R3, R4, R5, R7, R9 | derived |
| `{"receiver": "cobranca@example.com", "amount": "37"}` | buildImmediate | `"{\"calendario\":{\"expiracao\":86400},\"valor\":{\"original\":\"37.00\"},\"chave\":\"cobranca@example.com\"}"` | R3, R8 | derived |
| `{"receiver": "cobranca@example.com", "amount": "123.45", "dueDate": "2020-12-31", "payerTaxId": "11222333000181", "payerName": "Empresa de Alimentos SA", "validityDays": "30", "fineType": "2", "fineValue": "15.00", "interestType": "2", "interestValue": "2.00", "discountType": "1", "discountValue": "30.00", "discountDate": "2020-11-30", "message": "Cobrança dos serviços prestados."}` | buildDue | `"{\"calendario\":{\"dataDeVencimento\":\"2020-12-31\",\"validadeAposVencimento\":30},\"devedor\":{\"cnpj\":\"11222333000181\",\"nome\":\"Empresa de Alimentos SA\"},\"valor\":{\"original\":\"123.45\",\"multa\":{\"modalidade\":2,\"valorPerc\":\"15.00\"},\"juros\":{\"modalidade\":2,\"valorPerc\":\"2.00\"},\"desconto\":{\"modalidade\":1,\"descontoDataFixa\":[{\"data\":\"2020-11-30\",\"valorPerc\":\"30.00\"}]}},\"chave\":\"cobranca@example.com\",\"solicitacaoPagador\":\"Cobrança dos serviços prestados.\"}"` | R3, R10, R12, R13, R15 | derived |
| `{"receiver": "cobranca@example.com", "amount": "123.45", "dueDate": "2020-12-31", "payerTaxId": "11222333000181", "payerName": "Empresa de Alimentos SA"}` | buildDue | `"{\"calendario\":{\"dataDeVencimento\":\"2020-12-31\",\"validadeAposVencimento\":30},\"devedor\":{\"cnpj\":\"11222333000181\",\"nome\":\"Empresa de Alimentos SA\"},\"valor\":{\"original\":\"123.45\"},\"chave\":\"cobranca@example.com\"}"` | R3, R11 | derived |
| `"2020-10-20", 4, []` | getLastPaymentDate | `"2020-10-26"` | R16, R17 | derived |
| `"2020-12-25", 0, []` | getLastPaymentDate | `"2020-12-28"` | R16, R17 | derived |
| `"2020-12-25", 1, []` | getLastPaymentDate | `"2020-12-29"` | R16, R17 | derived |
| `"2020-12-25", 3, []` | getLastPaymentDate | `"2020-12-31"` | R16, R17 | derived |
| `"2020-12-25", 4, []` | getLastPaymentDate | `"2021-01-04"` | R16, R17 | derived |
| `"2021-08-27", 5, []` | getLastPaymentDate | `"2021-09-01"` | R16, R17 | derived |
| `"2021-08-28", 5, []` | getLastPaymentDate | `"2021-09-06"` | R16, R17 | derived |

## Open points

1. **Fields left out (DEC-413):** `loc`, `infoAdicionais`, `tributo` (CBS and IBS), `retirada` (Pix withdrawal and change), `modalidadeAlteracao`, the address of the payer and more than one discount date. Who needs them adds them to the JSON.
2. **Amount to pay with fine, interest and discount.** The specification read does not say how to round or how to count months. It stays with the PSP.
