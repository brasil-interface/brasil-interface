# Pix recebido (`pixPayment`)

> Catálogo (gerado, não editar): família `payments` · `pixPayment.buildRefund` (official, read), `pixPayment.getCharges` (official, read), `pixPayment.getPayments` (official, read), `pixPayment.getRefunds` (official, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Lê o corpo que o PSP envia ao seu webhook quando chega um Pix, quando uma devolução termina ou quando uma cobrança muda. Monta também o corpo que pede uma devolução. A biblioteca não recebe nem envia nada: o servidor e o cliente HTTP são seus. `getPayments` e `getRefunds` leem também a resposta de `GET /pix`, que tem a mesma lista. A devolução se pede em `PUT /pix/{e2eid}/devolucao/{id}`, com um `id` seu, de 1 a 35 letras e dígitos.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `bcb-pix-api` | BCB, API Pix 2.11.0, especificação OpenAPI | 1 | Pix, WebhookPixBody, WebhookCobBody, WebhookCobVBody; schemas | read | Repositório oficial bacen/pix-api, commit ad1361cb |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `pixPayment.buildRefund` | build | `(fields: record<RefundInput>) -> string` com `RefundInput = { amount: decimal, nature: optional<string>, description: optional<string> }` | nenhuma | `invalid_argument` |
| `pixPayment.getPayments` | convert | `(body: string) -> list<record<PixPaymentInfo>>` com `PixPaymentInfo = { endToEndId: string, amount: decimal, paidAt: string, txid: optional<string>, receiver: optional<string>, message: optional<string> }` | nenhuma | `invalid_input` |
| `pixPayment.getRefunds` | convert | `(body: string) -> list<record<PixRefundInfo>>` com `PixRefundInfo = { endToEndId: string, refundId: string, returnId: string, amount: decimal, status: string, nature: string, requestedAt: optional<string>, settledAt: optional<string>, reason: optional<string> }` | nenhuma | `invalid_input` |
| `pixPayment.getCharges` | convert | `(body: string) -> list<record<PixChargeNotice>>` com `PixChargeNotice = { type: string, txid: string, status: string, amount: optional<decimal>, pixCode: optional<string> }` | nenhuma | `invalid_input` |

## Normalização

Os campos de `buildRefund` são usados como vêm. Nos corpos lidos, só os espaços em volta do JSON são ignorados.

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `pixPayment.R1` | O resultado é um JSON sem espaços, com `valor`, `natureza` e `descricao` nessa ordem, escrito como em `pixCharge.R3`. Campo opcional ausente ou `null` não aparece. `amount` ausente, `null` ou um campo que não é texto gera `invalid_argument`. O erro é do primeiro campo errado | buildRefund | DEC-414 | convention | n/a |
| `pixPayment.R2` | `amount` é maior que zero, na forma de `pixCharge.R5`. A soma das devoluções não passa do valor do Pix: quem confere é o PSP | buildRefund | `bcb-pix-api` schemas DevolucaoSolicitada.valor | official | read |
| `pixPayment.R3` | `nature` é `ORIGINAL`, para um Pix comum ou a compra de um Pix Troco, ou `RETIRADA`, para um Pix Saque ou o troco. Sem ela, vale `ORIGINAL` | buildRefund | `bcb-pix-api` schemas DevolucaoSolicitadaNatureza | official | read |
| `pixPayment.R4` | `description` é o texto mostrado ao pagador, de 1 a 140 caracteres, sem caractere de controle (`pixCharge.R2`) | buildRefund | `bcb-pix-api` schemas DevolucaoSolicitada.descricao | official | read |
| `pixPayment.R5` | O corpo tem até 1.000.000 de caracteres, no lugar do limite de C-NORM-8, e é um objeto JSON (RFC 8259), com espaços em volta ou não. Outro valor gera `invalid_input`, e também um campo lido que tem o tipo errado ou está vazio. Um campo opcional ausente ou `null` é nenhum. Campos que a função não lê são ignorados: a API pode ganhar campos e status novos, e um status vem como está. Todo valor em reais tem de 1 a 10 dígitos, um ponto e duas casas. As horas vêm como estão | getPayments, getRefunds, getCharges | `bcb-pix-api` Evolução da API Pix; schemas Pix, Devolucao, CobStatus | official | read |
| `pixPayment.R6` | Cada item da lista `pix` dá um pagamento, na ordem: `endToEndId`, `valor` e `horario` são obrigatórios; `txid`, `chave` (em `receiver`) e `infoPagador` (em `message`) são opcionais. Um corpo sem a lista `pix` gera `invalid_input` | getPayments | `bcb-pix-api` requestBodies WebhookPixBody; schemas Pix | official | read |
| `pixPayment.R7` | Cada item de `devolucoes`, de cada item de `pix`, dá uma devolução, na ordem: `id` (em `refundId`), `rtrId` (em `returnId`), `valor`, `horario` e `status` são obrigatórios. Sem `natureza`, vale `ORIGINAL`. `horario.solicitacao`, `horario.liquidacao` e `motivo` são opcionais. Um corpo sem a lista `pix` gera `invalid_input` | getRefunds | `bcb-pix-api` schemas Devolucao, DevolucaoNatureza | official | read |
| `pixPayment.R8` | Cada item da lista `cobs` dá uma cobrança com `type` `immediate`, e cada item de `cobsv`, com `due`, nessa ordem. `txid` e `status` são obrigatórios; `valor.original` e `pixCopiaECola` (em `pixCode`) são opcionais. Um corpo sem nenhuma das duas listas gera `invalid_input` | getCharges | `bcb-pix-api` requestBodies WebhookCobBody, WebhookCobVBody; schemas CobNotification, CobVNotification | official | read |

## Casos de borda

- **O aviso não prova o pagamento.** O PSP se identifica com certificado (mTLS), e quem confere é o seu servidor. Se ele não confere, consulte `GET /pix/{e2eid}` antes de entregar o produto.
- O mesmo Pix pode chegar mais de uma vez, por exemplo quando uma devolução termina. Use `endToEndId` para não contar duas vezes.
- Um exemplo oficial escreve `devolucoes` como objeto. O esquema diz lista, e a função só aceita lista. Dois exemplos têm `endToEndId` com mais de 32 caracteres, por isso o tamanho não é conferido.
- Chave JSON repetida, escape de substituto isolado (`\uD800`), ou mais de 64 níveis de aninhamento: o resultado depende da linguagem.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
|---|---|---|---|---|
| `{"amount": "7.89"}` | buildRefund | `"{\"valor\":\"7.89\"}"` | R1, R2 | derived |
| `{"amount": "7.89", "nature": "RETIRADA", "description": "Troco \"devolvido\""}` | buildRefund | `"{\"valor\":\"7.89\",\"natureza\":\"RETIRADA\",\"descricao\":\"Troco \\\"devolvido\\\"\"}"` | R1, R3, R4 | derived |
| `"{\"pix\":[{\"endToEndId\":\"E12345678202009091221kkkkkkkkkkk\",\"txid\":\"c3e0e7a4e7f1469a9f782d3d4999343c\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\",\"devolucoes\":[{\"id\":\"123ABC\",\"rtrId\":\"D12345678202009091221abcdf098765\",\"valor\":\"10.00\",\"horario\":{\"solicitacao\":\"2020-09-09T20:15:00.358Z\"},\"status\":\"EM_PROCESSAMENTO\"}]},{\"endToEndId\":\"E87654321202009091221dfghi123456\",\"txid\":\"971122d8f37211eaadc10242ac120002\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\"}]}"` | getPayments | `[{"endToEndId": "E12345678202009091221kkkkkkkkkkk", "amount": "110.00", "paidAt": "2020-09-09T20:15:00.358Z", "txid": "c3e0e7a4e7f1469a9f782d3d4999343c", "receiver": null, "message": "0123456789"}, {"endToEndId": "E87654321202009091221dfghi123456", "amount": "110.00", "paidAt": "2020-09-09T20:15:00.358Z", "txid": "971122d8f37211eaadc10242ac120002", "receiver": null, "message": "0123456789"}]` | R5, R6 | derived |
| `"{\"pix\":[{\"endToEndId\":\"E12345678202009091221kkkkkkkkkkk\",\"txid\":\"c3e0e7a4e7f1469a9f782d3d4999343c\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\",\"devolucoes\":[{\"id\":\"123ABC\",\"rtrId\":\"D12345678202009091221abcdf098765\",\"valor\":\"10.00\",\"horario\":{\"solicitacao\":\"2020-09-09T20:15:00.358Z\"},\"status\":\"EM_PROCESSAMENTO\"}]},{\"endToEndId\":\"E87654321202009091221dfghi123456\",\"txid\":\"971122d8f37211eaadc10242ac120002\",\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\",\"infoPagador\":\"0123456789\"}]}"` | getRefunds | `[{"endToEndId": "E12345678202009091221kkkkkkkkkkk", "refundId": "123ABC", "returnId": "D12345678202009091221abcdf098765", "amount": "10.00", "status": "EM_PROCESSAMENTO", "nature": "ORIGINAL", "requestedAt": "2020-09-09T20:15:00.358Z", "settledAt": null, "reason": null}]` | R5, R7 | derived |
| `"{\"cobs\":[{\"calendario\":{\"criacao\":\"2020-09-09T20:15:00.358Z\",\"expiracao\":3600},\"txid\":\"7978c0c97ea847e78e8849634473c1f1\",\"revisao\":0,\"status\":\"ATIVA\",\"valor\":{\"original\":\"37.00\"},\"chave\":\"cobranca@example.com\",\"pixCopiaECola\":\"00020101\"}]}"` | getCharges | `[{"type": "immediate", "txid": "7978c0c97ea847e78e8849634473c1f1", "status": "ATIVA", "amount": "37.00", "pixCode": "00020101"}]` | R5, R8 | derived |

## Pontos em aberto

1. **Partes do valor.** `componentesValor` (juros, multa, saque) e `tributo` não são lidos. Podem vir depois como campos novos.
