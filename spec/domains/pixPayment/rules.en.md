# Received Pix (`pixPayment`)

> Catalog (generated, do not edit): family `payments` · `pixPayment.buildRefund` (official, read), `pixPayment.getCharges` (official, read), `pixPayment.getPayments` (official, read), `pixPayment.getRefunds` (official, read)
>
> PT-BR is normative (C-DOC-1). This file must carry the same rule ids as `rules.pt-br.md`.

## What it is

Reads the body the PSP sends to your webhook when a Pix arrives, when a refund ends or when a charge changes. It also builds the body that asks for a refund. The library receives and sends nothing: the server and the HTTP client are yours. `getPayments` and `getRefunds` also read the answer of `GET /pix`, which has the same list. A refund is requested with `PUT /pix/{e2eid}/devolucao/{id}`, with an `id` of yours, 1 to 35 letters and digits.

## Sources

| Id | Source | Tier | Locator | Status | Notes |
|---|---|---|---|---|---|
| `bcb-pix-api` | BCB, Pix API 2.11.0, OpenAPI specification | 1 | Pix, WebhookPixBody, WebhookCobBody, WebhookCobVBody; schemas | read | Official repository bacen/pix-api, commit ad1361cb |

## Functions

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `pixPayment.buildRefund` | build | `(fields: record<RefundInput>) -> string` where `RefundInput = { amount: decimal, nature: optional<string>, description: optional<string> }` | none | `invalid_argument` |
| `pixPayment.getPayments` | convert | `(body: string) -> list<record<PixPaymentInfo>>` where `PixPaymentInfo = { endToEndId: string, amount: decimal, paidAt: string, txid: optional<string>, receiver: optional<string>, message: optional<string> }` | none | `invalid_input` |
| `pixPayment.getRefunds` | convert | `(body: string) -> list<record<PixRefundInfo>>` where `PixRefundInfo = { endToEndId: string, refundId: string, returnId: string, amount: decimal, status: string, nature: string, requestedAt: optional<string>, settledAt: optional<string>, reason: optional<string> }` | none | `invalid_input` |
| `pixPayment.getCharges` | convert | `(body: string) -> list<record<PixChargeNotice>>` where `PixChargeNotice = { type: string, txid: string, status: string, amount: optional<decimal>, pixCode: optional<string> }` | none | `invalid_input` |

## Normalisation

The fields of `buildRefund` are used as they come. In the bodies read, only the spaces around the JSON are ignored.

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `pixPayment.R1` | The result is JSON with no spaces, with `valor`, `natureza` and `descricao` in that order, written as in `pixCharge.R3`. An optional field that is absent or `null` is left out. An `amount` that is absent or `null`, or a field that is not text, raises `invalid_argument`. The error is of the first wrong field | buildRefund | DEC-414 | convention | n/a |
| `pixPayment.R2` | `amount` is above zero, in the form of `pixCharge.R5`. The refunds add up to no more than the Pix: the PSP checks that | buildRefund | `bcb-pix-api` schemas DevolucaoSolicitada.valor | official | read |
| `pixPayment.R3` | `nature` is `ORIGINAL`, for a common Pix or the purchase of a Pix with change, or `RETIRADA`, for a cash withdrawal or the change. Without it, it is `ORIGINAL` | buildRefund | `bcb-pix-api` schemas DevolucaoSolicitadaNatureza | official | read |
| `pixPayment.R4` | `description` is the text shown to the payer, 1 to 140 characters, with no control character (`pixCharge.R2`) | buildRefund | `bcb-pix-api` schemas DevolucaoSolicitada.descricao | official | read |
| `pixPayment.R5` | The body has up to 1,000,000 characters, in place of the cap of C-NORM-8, and is a JSON object (RFC 8259), with or without spaces around it. Any other value raises `invalid_input`, and so does a field that is read and has the wrong type or is empty. An optional field that is absent or `null` is none. Fields the function does not read are ignored: the API can gain fields and statuses, and a status comes as it is. Every amount in reais has 1 to 10 digits, a point and two places. Times come as they are | getPayments, getRefunds, getCharges | `bcb-pix-api` Evolução da API Pix; schemas Pix, Devolucao, CobStatus | official | read |
| `pixPayment.R6` | Each item of the list `pix` gives a payment, in order: `endToEndId`, `valor` and `horario` are required; `txid`, `chave` (in `receiver`) and `infoPagador` (in `message`) are optional. A body without the list `pix` raises `invalid_input` | getPayments | `bcb-pix-api` requestBodies WebhookPixBody; schemas Pix | official | read |
| `pixPayment.R7` | Each item of `devolucoes`, of each item of `pix`, gives a refund, in order: `id` (in `refundId`), `rtrId` (in `returnId`), `valor`, `horario` and `status` are required. Without `natureza`, it is `ORIGINAL`. `horario.solicitacao`, `horario.liquidacao` and `motivo` are optional. A body without the list `pix` raises `invalid_input` | getRefunds | `bcb-pix-api` schemas Devolucao, DevolucaoNatureza | official | read |
| `pixPayment.R8` | Each item of the list `cobs` gives a charge with `type` `immediate`, and each item of `cobsv`, with `due`, in that order. `txid` and `status` are required; `valor.original` and `pixCopiaECola` (in `pixCode`) are optional. A body with neither list raises `invalid_input` | getCharges | `bcb-pix-api` requestBodies WebhookCobBody, WebhookCobVBody; schemas CobNotification, CobVNotification | official | read |

## Edge cases

- **The notification does not prove the payment.** The PSP identifies itself with a certificate (mTLS), and your server is what checks it. If it does not, ask `GET /pix/{e2eid}` before you deliver.
- The same Pix can arrive more than once, for example when a refund ends. Use `endToEndId` so you do not count it twice.
- One official example writes `devolucoes` as an object. The schema says list, and the function takes only a list. Two examples have an `endToEndId` with more than 32 characters, so the length is not checked.
- A repeated JSON key, a lone surrogate escape (`\uD800`), or nesting deeper than 64 levels: the result depends on the language.

## Examples

| Input | Function | Result | Rules | Case source kind |
|---|---|---|---|---|
| `{"amount": "7.89"}` | buildRefund | `"{\"valor\":\"7.89\"}"` | R1, R2 | derived |
| `{"amount": "7.89", "nature": "RETIRADA", "description": "Troco \"devolvido\""}` | buildRefund | `"{\"valor\":\"7.89\",\"natureza\":\"RETIRADA\",\"descricao\":\"Troco \\\"devolvido\\\"\"}"` | R1, R3, R4 | derived |
| `"{\"pix\":[{\"endToEndId\":\"E12345678202009091221kkkkkkkkkkk\",\"txid\":\"c3e0e7a4e7f1469a9f782d3d4999343c\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\",\"devolucoes\":[{\"id\":\"123ABC\",\"rtrId\":\"D12345678202009091221abcdf098765\",\"valor\":\"10.00\",\"horario\":{\"solicitacao\":\"2020-09-09T20:15:00.358Z\"},\"status\":\"EM_PROCESSAMENTO\"}]},{\"endToEndId\":\"E87654321202009091221dfghi123456\",\"txid\":\"971122d8f37211eaadc10242ac120002\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\"}]}"` | getPayments | `[{"endToEndId": "E12345678202009091221kkkkkkkkkkk", "amount": "110.00", "paidAt": "2020-09-09T20:15:00.358Z", "txid": "c3e0e7a4e7f1469a9f782d3d4999343c", "receiver": null, "message": "0123456789"}, {"endToEndId": "E87654321202009091221dfghi123456", "amount": "110.00", "paidAt": "2020-09-09T20:15:00.358Z", "txid": "971122d8f37211eaadc10242ac120002", "receiver": null, "message": "0123456789"}]` | R5, R6 | derived |
| `"{\"pix\":[{\"endToEndId\":\"E12345678202009091221kkkkkkkkkkk\",\"txid\":\"c3e0e7a4e7f1469a9f782d3d4999343c\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\",\"devolucoes\":[{\"id\":\"123ABC\",\"rtrId\":\"D12345678202009091221abcdf098765\",\"valor\":\"10.00\",\"horario\":{\"solicitacao\":\"2020-09-09T20:15:00.358Z\"},\"status\":\"EM_PROCESSAMENTO\"}]},{\"endToEndId\":\"E87654321202009091221dfghi123456\",\"txid\":\"971122d8f37211eaadc10242ac120002\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\"}]}"` | getRefunds | `[{"endToEndId": "E12345678202009091221kkkkkkkkkkk", "refundId": "123ABC", "returnId": "D12345678202009091221abcdf098765", "amount": "10.00", "status": "EM_PROCESSAMENTO", "nature": "ORIGINAL", "requestedAt": "2020-09-09T20:15:00.358Z", "settledAt": null, "reason": null}]` | R5, R7 | derived |
| `"{\"cobs\":[{\"calendario\":{\"criacao\":\"2020-09-09T20:15:00.358Z\",\"expiracao\":3600},\"txid\":\"7978c0c97ea847e78e8849634473c1f1\",\"revisao\":0,\"status\":\"ATIVA\",\"valor\":{\"original\":\"37.00\"},\"chave\":\"cobranca@example.com\",\"pixCopiaECola\":\"00020101\"}]}"` | getCharges | `[{"type": "immediate", "txid": "7978c0c97ea847e78e8849634473c1f1", "status": "ATIVA", "amount": "37.00", "pixCode": "00020101"}]` | R5, R8 | derived |

## Open points

1. **Parts of the amount.** `componentesValor` (interest, fine, withdrawal) and `tributo` are not read. They can come later as new fields.
