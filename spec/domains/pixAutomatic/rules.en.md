# Pix Automático (`pixAutomatic`)

> Catalog (generated, do not edit): family `payments` · `pixAutomatic.buildCharge` (official, read), `pixAutomatic.buildConfirmation` (official, read), `pixAutomatic.buildRecurrence` (official, read), `pixAutomatic.getCharges` (official, read), `pixAutomatic.getRecurrenceInfo` (official, read), `pixAutomatic.getRecurrences` (official, read), `pixAutomatic.isValidRecurrenceId` (official, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

Pix Automático charges an amount that repeats, with one authorisation. The receiver creates the recurrence (`POST /rec`), asks the payer to confirm it (`POST /solicrec`) or shows a QR code, and then creates each charge (`PUT /cobr/{txid}` or `POST /cobr`). The functions build the JSON body of each request and read the notifications the PSP sends. The library sends and receives nothing: the HTTP client and the server are yours.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `bcb-pix-api` | BCB, Pix API 2.11.0, OpenAPI specification | 1 | Rec, SolicRec, CobR, WebhookRecBody, WebhookCobRBody; schemas; error types | read | Official repository bacen/pix-api, commit ad1361cb |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `pixAutomatic.isValidRecurrenceId` | predicate | `(value: string) -> bool` | none | none |
| `pixAutomatic.getRecurrenceInfo` | inspect | `(value: string) -> record<RecurrenceIdInfo>` where `RecurrenceIdInfo = { allowsRetry: bool, ispb: string, createdOn: date }` | none | `invalid_input` |
| `pixAutomatic.buildRecurrence` | build | `(fields: record<RecurrenceInput>) -> string` where `RecurrenceInput = { contract: string, payerTaxId: string, payerName: string, startDate: date, frequency: string, retryPolicy: string, endDate: optional<date>, description: optional<string>, amount: optional<decimal>, minimumAmount: optional<decimal>, location: optional<string>, txid: optional<string> }` | none | `invalid_argument` |
| `pixAutomatic.buildConfirmation` | build | `(fields: record<ConfirmationInput>) -> string` where `ConfirmationInput = { recurrenceId: string, expiresAt: string, payerTaxId: string, ispb: string, account: string, branch: optional<string> }` | none | `invalid_argument` |
| `pixAutomatic.buildCharge` | build | `(fields: record<RecurringChargeInput>) -> string` where `RecurringChargeInput = { recurrenceId: string, amount: decimal, dueDate: date, account: string, accountType: string, branch: optional<string>, adjustToBusinessDay: optional<string>, message: optional<string> }` | none | `invalid_argument` |
| `pixAutomatic.getRecurrences` | convert | `(body: string) -> list<record<RecurrenceNotice>>` where `RecurrenceNotice = { recurrenceId: string, status: string, reasonCode: optional<string>, reason: optional<string> }` | none | `invalid_input` |
| `pixAutomatic.getCharges` | convert | `(body: string) -> list<record<RecurringChargeNotice>>` where `RecurringChargeNotice = { recurrenceId: string, txid: string, status: string, amount: optional<decimal>, reasonCode: optional<string>, reason: optional<string> }` | none | `invalid_input` |

## Normalisation

`value`, `recurrenceId` and `payerTaxId` are trimmed (C-NORM-2). The other fields are used as they come.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `pixAutomatic.R1` | The id has 29 characters: `R`; `R` when it allows a retry after the due date or `N` when it does not; the ISPB, 8 characters of `0-9` and `A-Z`; the creation date, `YYYYMMDD`, a day that exists; and 11 letters or digits. Upper and lower case differ | isValidRecurrenceId, getRecurrenceInfo | `bcb-pix-api` schemas RecId | official | read |
| `pixAutomatic.R2` | `allowsRetry`, `ispb` and `createdOn` are read from the positions of R1. An id that `isValidRecurrenceId` refuses raises `invalid_input` | getRecurrenceInfo | C-SIG-6 | convention | n/a |
| `pixAutomatic.R3` | The result is the JSON body of the request, with no spaces, written as in `pixCharge.R3`, with the fields in the order of the cases. An optional field that is absent or `null` is left out, except `adjustToBusinessDay` (R13). A required field that is absent, `null` or not text raises `invalid_argument`. With more than one wrong field, the error is of the first one in the order of the type; where the type of the language requires the field, an absent one can come first | buildRecurrence, buildConfirmation, buildCharge | DEC-415 | convention | n/a |
| `pixAutomatic.R4` | The texts have no control character (`pixCharge.R2`). `contract` and `description` have 1 to 35 characters, `payerName` 1 to 140, and `message` 1 to 140. `payerTaxId` is a valid CPF or CNPJ, masked or not | buildRecurrence, buildCharge | `bcb-pix-api` schemas RecBase.vinculo, PessoaFisicaRecorrencia, CobRBase.infoAdicional | official | read |
| `pixAutomatic.R5` | `frequency` is `SEMANAL` (weekly), `MENSAL` (monthly), `TRIMESTRAL` (quarterly), `SEMESTRAL` (half-yearly) or `ANUAL` (yearly). `retryPolicy` is `NAO_PERMITE` (no retry) or `PERMITE_3R_7D` | buildRecurrence | `bcb-pix-api` schemas RecBase.calendario.periodicidade, RecConfiguracao | official | read |
| `pixAutomatic.R6` | `startDate`, `endDate` and `dueDate` are days that exist, `YYYY-MM-DD`. `endDate` is not before `startDate`; without it, the recurrence has no end. The function has no clock: the PSP refuses a date in the past | buildRecurrence, buildCharge | `bcb-pix-api` schemas RecBase.calendario; erros RecOperacaoInvalida | official | read |
| `pixAutomatic.R7` | Every amount is above zero, in the form of `pixCharge.R5`. In the recurrence, `amount` is the fixed amount and `minimumAmount` the lowest maximum the payer can set, when the amount varies: both together raise `invalid_argument`, in `minimumAmount` | buildRecurrence, buildCharge | `bcb-pix-api` schemas RecBase.valor; erros RecOperacaoInvalida | official | read |
| `pixAutomatic.R8` | `location` is the number of the location of `POST /locrec`, in 1 to 16 digits, from 0 to 9007199254740991, to show a QR code. `txid` is that of the immediate charge the payer pays when authorising (journey 3), in the form of `pixCharge.R1`, not trimmed. The cap of `location` is ours (DEC-415) | buildRecurrence | `bcb-pix-api` schemas PayloadLocationRecId, RecAtivacaoSolicitada, TxId | official | read |
| `pixAutomatic.R9` | `recurrenceId` is an id that `isValidRecurrenceId` accepts | buildConfirmation, buildCharge | `bcb-pix-api` schemas RecId | official | read |
| `pixAutomatic.R10` | `expiresAt` is the time the request expires, in the form of RFC 3339 with upper case `T` and `Z`: `YYYY-MM-DDTHH:MM:SS`, a fraction of a second if any, and `Z` or the offset `±HH:MM`. The day exists, and the time goes up to 23:59:59 | buildConfirmation | `bcb-pix-api` schemas SolicRecBase.calendario | official | read |
| `pixAutomatic.R11` | `account` is the account, 1 to 20 characters, and `branch` 1 to 4, with no control character. In the confirmation they are the payer's, with the `ispb` of their PSP, 8 characters of `0-9` and `A-Z`, and `payerTaxId`, a valid CPF or CNPJ. In the charge, they are the receiver's | buildConfirmation, buildCharge | `bcb-pix-api` schemas DadosBancarios, DadosBancariosRecebedor | official | read |
| `pixAutomatic.R12` | `accountType` is `CORRENTE` (current), `POUPANCA` (savings) or `PAGAMENTO` (payment) | buildCharge | `bcb-pix-api` schemas DadosBancariosRecebedor.tipoConta | official | read |
| `pixAutomatic.R13` | `adjustToBusinessDay` is `true` or `false`: whether a due date that is not a business day moves to the next one. Without it, the body carries `true` | buildCharge | `bcb-pix-api` schemas CobRBase.ajusteDiaUtil | official | read |
| `pixAutomatic.R14` | The body has up to 1,000,000 characters, in place of the cap of C-NORM-8, and is a JSON object (RFC 8259), with or without spaces around it. Any other value raises `invalid_input`, and so does a field that is read and has the wrong type or is empty. An optional field that is absent or `null` is none. Fields the function does not read are ignored: the API can gain fields and statuses, and a status comes as it is. The reason for the end comes from `encerramento.rejeicao` or, without it or when empty, from `encerramento.cancelamento`: `codigo` in `reasonCode` and `descricao` in `reason`, both optional | getRecurrences, getCharges | `bcb-pix-api` Evolução da API Pix; schemas RecEncerramento, CobRAtualizacao | official | read |
| `pixAutomatic.R15` | Each item of the list `recs` gives a recurrence, in order, with `idRec` (in `recurrenceId`) and `status` required. A body without the list raises `invalid_input` | getRecurrences | `bcb-pix-api` requestBodies WebhookRecBody; schemas RecNotification | official | read |
| `pixAutomatic.R16` | Each item of the list `cobsr` gives a charge, in order, with `idRec` (in `recurrenceId`), `txid` and `status` required and `valor.original` optional, with 1 to 10 digits, a point and two places. A body without the list raises `invalid_input` | getCharges | `bcb-pix-api` requestBodies WebhookCobRBody; schemas CobRNotification | official | read |

## Edge cases

- To cancel a recurrence, a confirmation request or a charge: `PATCH` to the same address with the body `{"status":"CANCELADA"}`.
- A retry after the due date: `POST /cobr/{txid}/retentativa/{data}`, with no body, only when `allowsRetry`.
- The notification does not prove the payment: what `pixPayment` says applies.
- Each cycle of the recurrence takes one charge that was not rejected or cancelled. The PSP checks that.
- A repeated JSON key, a lone surrogate escape (`\uD800`), or nesting deeper than 64 levels: the result depends on the language.

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `"RR1234567820240115abcdefghijk"` | isValidRecurrenceId | `true` | R1 | derived |
| `"RR1234567820240115abcdefghijk"` | getRecurrenceInfo | `{"allowsRetry": true, "ispb": "12345678", "createdOn": "2024-01-15"}` | R2, R1 | derived |
| `{"contract": "63100862", "payerTaxId": "12345678909", "payerName": "Fulano de Tal", "startDate": "2024-04-01", "frequency": "MENSAL", "retryPolicy": "NAO_PERMITE", "endDate": "2025-04-01", "description": "Serviço de Streamming de Música.", "amount": "35.00", "location": "108", "txid": "33beb661beda44a8928fef47dbeb2dc5"}` | buildRecurrence | `"{\"vinculo\":{\"contrato\":\"63100862\",\"devedor\":{\"cpf\":\"12345678909\",\"nome\":\"Fulano de Tal\"},\"objeto\":\"Serviço de Streamming de Música.\"},\"calendario\":{\"dataInicial\":\"2024-04-01\",\"dataFinal\":\"2025-04-01\",\"periodicidade\":\"MENSAL\"},\"valor\":{\"valorRec\":\"35.00\"},\"politicaRetentativa\":\"NAO_PERMITE\",\"loc\":108,\"ativacao\":{\"dadosJornada\":{\"txid\":\"33beb661beda44a8928fef47dbeb2dc5\"}}}"` | R3, R4, R5, R6, R7, R8 | derived |
| `{"contract": "998782003", "payerTaxId": "11.222.333/0001-81", "payerName": "Beltrano da Silva", "startDate": "2024-10-10", "frequency": "ANUAL", "retryPolicy": "PERMITE_3R_7D", "minimumAmount": "5000"}` | buildRecurrence | `"{\"vinculo\":{\"contrato\":\"998782003\",\"devedor\":{\"cnpj\":\"11222333000181\",\"nome\":\"Beltrano da Silva\"}},\"calendario\":{\"dataInicial\":\"2024-10-10\",\"periodicidade\":\"ANUAL\"},\"valor\":{\"valorMinimoRecebedor\":\"5000.00\"},\"politicaRetentativa\":\"PERMITE_3R_7D\"}"` | R3, R7 | derived |
| `{"recurrenceId": "RN123456782024011577825445612", "expiresAt": "2023-12-20T12:17:11.926Z", "payerTaxId": "12345678909", "ispb": "91193552", "account": "550689", "branch": "2569"}` | buildConfirmation | `"{\"idRec\":\"RN123456782024011577825445612\",\"calendario\":{\"dataExpiracaoSolicitacao\":\"2023-12-20T12:17:11.926Z\"},\"destinatario\":{\"agencia\":\"2569\",\"conta\":\"550689\",\"cpf\":\"12345678909\",\"ispbParticipante\":\"91193552\"}}"` | R3, R9, R10, R11 | derived |
| `{"recurrenceId": "RR1234567820240115abcdefghijk", "amount": "106.07", "dueDate": "2024-04-15", "account": "012682", "accountType": "CORRENTE", "branch": "9708", "adjustToBusinessDay": "true", "message": "Serviços de Streamming de Música e Filmes."}` | buildCharge | `"{\"idRec\":\"RR1234567820240115abcdefghijk\",\"infoAdicional\":\"Serviços de Streamming de Música e Filmes.\",\"calendario\":{\"dataDeVencimento\":\"2024-04-15\"},\"valor\":{\"original\":\"106.07\"},\"ajusteDiaUtil\":true,\"recebedor\":{\"agencia\":\"9708\",\"conta\":\"012682\",\"tipoConta\":\"CORRENTE\"}}"` | R3, R9, R12, R13 | derived |
| `"{\"recs\":[{\"idRec\":\"RR1026652320240821lab77511abf\",\"status\":\"APROVADA\",\"atualizacao\":[{\"status\":\"CRIADA\",\"data\":\"2024-08-20T10:12:07.567Z\"},{\"status\":\"APROVADA\",\"data\":\"2024-08-22T12:43:53.337Z\"}],\"ativacao\":{\"tipoJornada\":\"JORNADA_3\",\"dadosJornada\":{\"txid\":\"r9eFIFmwcZ55Nm4RsKZAAtIvvCrlcNN6\"}}}]}"` | getRecurrences | `[{"recurrenceId": "RR1026652320240821lab77511abf", "status": "APROVADA", "reasonCode": null, "reason": null}]` | R14, R15 | derived |
| `"{\"cobsr\":[{\"idRec\":\"RR1234567820240115abcdefghijk\",\"txid\":\"3136957d93134f2184b369e8f1c0729d\",\"status\":\"ATIVA\",\"atualizacao\":[{\"status\":\"ATIVA\",\"data\":\"2024-08-20T12:34:21.300Z\"}],\"tentativas\":[{\"dataLiquidacao\":\"2024-08-20\",\"tipo\":\"AGND\",\"status\":\"SOLICITADA\",\"endToEndId\":\"E12345678202406201221abcdef12345\"}],\"valor\":{\"original\":\"100.00\"}}]}"` | getCharges | `[{"recurrenceId": "RR1234567820240115abcdefghijk", "txid": "3136957d93134f2184b369e8f1c0729d", "status": "ATIVA", "amount": "100.00", "reasonCode": null, "reason": null}]` | R14, R16 | derived |

## Open points

1. **Fields left out (DEC-415):** `recebedor.convenio`, `tributo` and the address of the payer. Who needs them adds them to the JSON.
2. **Days of the retries.** The specification read only gives the name `PERMITE_3R_7D`; the rules are in the Pix regulation, which was not read. No function computes those days.
