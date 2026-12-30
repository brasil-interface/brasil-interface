# Pix Automático (`pixAutomatic`)

> Catálogo (gerado, não editar): família `payments` · `pixAutomatic.buildCharge` (official, read), `pixAutomatic.buildConfirmation` (official, read), `pixAutomatic.buildRecurrence` (official, read), `pixAutomatic.getCharges` (official, read), `pixAutomatic.getRecurrenceInfo` (official, read), `pixAutomatic.getRecurrences` (official, read), `pixAutomatic.isValidRecurrenceId` (official, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

O Pix Automático cobra um valor que se repete, com uma autorização só. Quem recebe cria a recorrência (`POST /rec`), pede a confirmação do pagador (`POST /solicrec`) ou mostra um QR Code, e depois cria cada cobrança (`PUT /cobr/{txid}` ou `POST /cobr`). As funções montam o corpo JSON de cada pedido e leem os avisos que o PSP envia. A biblioteca não envia nem recebe nada: o cliente HTTP e o servidor são seus.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `bcb-pix-api` | BCB, API Pix 2.11.0, especificação OpenAPI | 1 | Rec, SolicRec, CobR, WebhookRecBody, WebhookCobRBody; schemas; tipos de erro | read | Repositório oficial bacen/pix-api, commit ad1361cb |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `pixAutomatic.isValidRecurrenceId` | predicate | `(value: string) -> bool` | nenhuma | nenhum |
| `pixAutomatic.getRecurrenceInfo` | inspect | `(value: string) -> record<RecurrenceIdInfo>` com `RecurrenceIdInfo = { allowsRetry: bool, ispb: string, createdOn: date }` | nenhuma | `invalid_input` |
| `pixAutomatic.buildRecurrence` | build | `(fields: record<RecurrenceInput>) -> string` com `RecurrenceInput = { contract: string, payerTaxId: string, payerName: string, startDate: date, frequency: string, retryPolicy: string, endDate: optional<date>, description: optional<string>, amount: optional<decimal>, minimumAmount: optional<decimal>, location: optional<string>, txid: optional<string> }` | nenhuma | `invalid_argument` |
| `pixAutomatic.buildConfirmation` | build | `(fields: record<ConfirmationInput>) -> string` com `ConfirmationInput = { recurrenceId: string, expiresAt: string, payerTaxId: string, ispb: string, account: string, branch: optional<string> }` | nenhuma | `invalid_argument` |
| `pixAutomatic.buildCharge` | build | `(fields: record<RecurringChargeInput>) -> string` com `RecurringChargeInput = { recurrenceId: string, amount: decimal, dueDate: date, account: string, accountType: string, branch: optional<string>, adjustToBusinessDay: optional<string>, message: optional<string> }` | nenhuma | `invalid_argument` |
| `pixAutomatic.getRecurrences` | convert | `(body: string) -> list<record<RecurrenceNotice>>` com `RecurrenceNotice = { recurrenceId: string, status: string, reasonCode: optional<string>, reason: optional<string> }` | nenhuma | `invalid_input` |
| `pixAutomatic.getCharges` | convert | `(body: string) -> list<record<RecurringChargeNotice>>` com `RecurringChargeNotice = { recurrenceId: string, txid: string, status: string, amount: optional<decimal>, reasonCode: optional<string>, reason: optional<string> }` | nenhuma | `invalid_input` |

## Normalização

`value`, `recurrenceId` e `payerTaxId` são aparados (C-NORM-2). Os outros campos são usados como vêm.

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `pixAutomatic.R1` | O id tem 29 caracteres: `R`; `R` se permite nova tentativa depois do vencimento ou `N` se não permite; o ISPB, 8 caracteres de `0-9` e `A-Z`; a data de criação, `AAAAMMDD`, um dia que existe; e 11 letras ou dígitos. Maiúsculas e minúsculas são diferentes | isValidRecurrenceId, getRecurrenceInfo | `bcb-pix-api` schemas RecId | official | read |
| `pixAutomatic.R2` | `allowsRetry`, `ispb` e `createdOn` são lidos das posições de R1. Um id que `isValidRecurrenceId` recusa gera `invalid_input` | getRecurrenceInfo | C-SIG-6 | convention | n/a |
| `pixAutomatic.R3` | O resultado é o corpo JSON do pedido, sem espaços, escrito como em `pixCharge.R3`, com os campos na ordem dos casos. Campo opcional ausente ou `null` não aparece, menos `adjustToBusinessDay` (R13). Campo obrigatório ausente, `null` ou que não é texto gera `invalid_argument`. Com mais de um campo errado, o erro é do primeiro na ordem do tipo; onde o tipo da linguagem exige o campo, um campo ausente pode vir antes | buildRecurrence, buildConfirmation, buildCharge | DEC-415 | convention | n/a |
| `pixAutomatic.R4` | Os textos não têm caractere de controle (`pixCharge.R2`). `contract` e `description` têm de 1 a 35 caracteres, `payerName`, de 1 a 140, e `message`, de 1 a 140. `payerTaxId` é um CPF ou CNPJ válido, com máscara ou sem | buildRecurrence, buildCharge | `bcb-pix-api` schemas RecBase.vinculo, PessoaFisicaRecorrencia, CobRBase.infoAdicional | official | read |
| `pixAutomatic.R5` | `frequency` é `SEMANAL`, `MENSAL`, `TRIMESTRAL`, `SEMESTRAL` ou `ANUAL`. `retryPolicy` é `NAO_PERMITE` ou `PERMITE_3R_7D` | buildRecurrence | `bcb-pix-api` schemas RecBase.calendario.periodicidade, RecConfiguracao | official | read |
| `pixAutomatic.R6` | `startDate`, `endDate` e `dueDate` são dias que existem, `AAAA-MM-DD`. `endDate` não vem antes de `startDate`; sem ela, a recorrência não tem fim. A função não tem relógio: o PSP recusa uma data passada | buildRecurrence, buildCharge | `bcb-pix-api` schemas RecBase.calendario; erros RecOperacaoInvalida | official | read |
| `pixAutomatic.R7` | Todo valor é maior que zero, na forma de `pixCharge.R5`. Na recorrência, `amount` é o valor fixo e `minimumAmount`, o piso que o pagador pode pôr como máximo, quando o valor varia: os dois juntos geram `invalid_argument`, em `minimumAmount` | buildRecurrence, buildCharge | `bcb-pix-api` schemas RecBase.valor; erros RecOperacaoInvalida | official | read |
| `pixAutomatic.R8` | `location` é o número da location de `POST /locrec`, em 1 a 16 dígitos, de 0 a 9007199254740991, para mostrar um QR Code. `txid` é o da cobrança imediata que o pagador paga ao autorizar (jornada 3), na forma de `pixCharge.R1`, sem aparar. O teto de `location` é nosso (DEC-415) | buildRecurrence | `bcb-pix-api` schemas PayloadLocationRecId, RecAtivacaoSolicitada, TxId | official | read |
| `pixAutomatic.R9` | `recurrenceId` é um id que `isValidRecurrenceId` aceita | buildConfirmation, buildCharge | `bcb-pix-api` schemas RecId | official | read |
| `pixAutomatic.R10` | `expiresAt` é a hora em que o pedido expira, na forma da RFC 3339 com `T` e `Z` maiúsculos: `AAAA-MM-DDTHH:MM:SS`, fração de segundo se houver, e `Z` ou o fuso `±HH:MM`. O dia existe, e a hora vai até 23:59:59 | buildConfirmation | `bcb-pix-api` schemas SolicRecBase.calendario | official | read |
| `pixAutomatic.R11` | `account` é a conta, de 1 a 20 caracteres, e `branch`, a agência, de 1 a 4, sem caractere de controle. Na confirmação são do pagador, com o `ispb` do PSP dele, 8 caracteres de `0-9` e `A-Z`, e o `payerTaxId`, um CPF ou CNPJ válido. Na cobrança, são de quem recebe | buildConfirmation, buildCharge | `bcb-pix-api` schemas DadosBancarios, DadosBancariosRecebedor | official | read |
| `pixAutomatic.R12` | `accountType` é `CORRENTE`, `POUPANCA` ou `PAGAMENTO` | buildCharge | `bcb-pix-api` schemas DadosBancariosRecebedor.tipoConta | official | read |
| `pixAutomatic.R13` | `adjustToBusinessDay` é `true` ou `false`: se um vencimento em dia não útil passa para o próximo dia útil. Sem ele, o corpo leva `true` | buildCharge | `bcb-pix-api` schemas CobRBase.ajusteDiaUtil | official | read |
| `pixAutomatic.R14` | O corpo tem até 1.000.000 de caracteres, no lugar do limite de C-NORM-8, e é um objeto JSON (RFC 8259), com espaços em volta ou não. Outro valor gera `invalid_input`, e também um campo lido que tem o tipo errado ou está vazio. Um campo opcional ausente ou `null` é nenhum. Campos que a função não lê são ignorados: a API pode ganhar campos e status novos, e um status vem como está. O motivo do fim vem de `encerramento.rejeicao` ou, sem ela ou vazia, de `encerramento.cancelamento`: `codigo` em `reasonCode` e `descricao` em `reason`, ambos opcionais | getRecurrences, getCharges | `bcb-pix-api` Evolução da API Pix; schemas RecEncerramento, CobRAtualizacao | official | read |
| `pixAutomatic.R15` | Cada item da lista `recs` dá uma recorrência, na ordem, com `idRec` (em `recurrenceId`) e `status` obrigatórios. Um corpo sem a lista gera `invalid_input` | getRecurrences | `bcb-pix-api` requestBodies WebhookRecBody; schemas RecNotification | official | read |
| `pixAutomatic.R16` | Cada item da lista `cobsr` dá uma cobrança, na ordem, com `idRec` (em `recurrenceId`), `txid` e `status` obrigatórios e `valor.original` opcional, com 1 a 10 dígitos, um ponto e duas casas. Um corpo sem a lista gera `invalid_input` | getCharges | `bcb-pix-api` requestBodies WebhookCobRBody; schemas CobRNotification | official | read |

## Casos de borda

- Cancelar uma recorrência, um pedido de confirmação ou uma cobrança: `PATCH` no mesmo endereço com o corpo `{"status":"CANCELADA"}`.
- Nova tentativa depois do vencimento: `POST /cobr/{txid}/retentativa/{data}`, sem corpo, só se `allowsRetry`.
- O aviso não prova o pagamento: vale o que está em `pixPayment`.
- Em cada ciclo da recorrência só cabe uma cobrança que não foi rejeitada nem cancelada. Quem confere é o PSP.
- Chave JSON repetida, escape de substituto isolado (`\uD800`), ou mais de 64 níveis de aninhamento: o resultado depende da linguagem.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
|---|---|---|---|---|
| `"RR1234567820240115abcdefghijk"` | isValidRecurrenceId | `true` | R1 | derived |
| `"RR1234567820240115abcdefghijk"` | getRecurrenceInfo | `{"allowsRetry": true, "ispb": "12345678", "createdOn": "2024-01-15"}` | R2, R1 | derived |
| `{"contract": "63100862", "payerTaxId": "12345678909", "payerName": "Fulano de Tal", "startDate": "2024-04-01", "frequency": "MENSAL", "retryPolicy": "NAO_PERMITE", "endDate": "2025-04-01", "description": "Serviço de Streamming de Música.", "amount": "35.00", "location": "108", "txid": "33beb661beda44a8928fef47dbeb2dc5"}` | buildRecurrence | `"{\"vinculo\":{\"contrato\":\"63100862\",\"devedor\":{\"cpf\":\"12345678909\",\"nome\":\"Fulano de Tal\"},\"objeto\":\"Serviço de Streamming de Música.\"},\"calendario\":{\"dataInicial\":\"2024-04-01\",\"dataFinal\":\"2025-04-01\",\"periodicidade\":\"MENSAL\"},\"valor\":{\"valorRec\":\"35.00\"},\"politicaRetentativa\":\"NAO_PERMITE\",\"loc\":108,\"ativacao\":{\"dadosJornada\":{\"txid\":\"33beb661beda44a8928fef47dbeb2dc5\"}}}"` | R3, R4, R5, R6, R7, R8 | derived |
| `{"contract": "998782003", "payerTaxId": "11.222.333/0001-81", "payerName": "Beltrano da Silva", "startDate": "2024-10-10", "frequency": "ANUAL", "retryPolicy": "PERMITE_3R_7D", "minimumAmount": "5000"}` | buildRecurrence | `"{\"vinculo\":{\"contrato\":\"998782003\",\"devedor\":{\"cnpj\":\"11222333000181\",\"nome\":\"Beltrano da Silva\"}},\"calendario\":{\"dataInicial\":\"2024-10-10\",\"periodicidade\":\"ANUAL\"},\"valor\":{\"valorMinimoRecebedor\":\"5000.00\"},\"politicaRetentativa\":\"PERMITE_3R_7D\"}"` | R3, R7 | derived |
| `{"recurrenceId": "RN123456782024011577825445612", "expiresAt": "2023-12-20T12:17:11.926Z", "payerTaxId": "12345678909", "ispb": "91193552", "account": "550689", "branch": "2569"}` | buildConfirmation | `"{\"idRec\":\"RN123456782024011577825445612\",\"calendario\":{\"dataExpiracaoSolicitacao\":\"2023-12-20T12:17:11.926Z\"},\"destinatario\":{\"agencia\":\"2569\",\"conta\":\"550689\",\"cpf\":\"12345678909\",\"ispbParticipante\":\"91193552\"}}"` | R3, R9, R10, R11 | derived |
| `{"recurrenceId": "RR1234567820240115abcdefghijk", "amount": "106.07", "dueDate": "2024-04-15", "account": "012682", "accountType": "CORRENTE", "branch": "9708", "adjustToBusinessDay": "true", "message": "Serviços de Streamming de Música e Filmes."}` | buildCharge | `"{\"idRec\":\"RR1234567820240115abcdefghijk\",\"infoAdicional\":\"Serviços de Streamming de Música e Filmes.\",\"calendario\":{\"dataDeVencimento\":\"2024-04-15\"},\"valor\":{\"original\":\"106.07\"},\"ajusteDiaUtil\":true,\"recebedor\":{\"agencia\":\"9708\",\"conta\":\"012682\",\"tipoConta\":\"CORRENTE\"}}"` | R3, R9, R12, R13 | derived |
| `"{\"recs\":[{\"idRec\":\"RR1026652320240821lab77511abf\",\"status\":\"APROVADA\",\"atualizacao\":[{\"status\":\"CRIADA\",\"data\":\"2024-08-20T10:12:07.567Z\"},{\"status\":\"APROVADA\",\"data\":\"2024-08-22T12:43:53.337Z\"}],\"ativacao\":{\"tipoJornada\":\"JORNADA_3\",\"dadosJornada\":{\"txid\":\"r9eFIFmwcZ55Nm4RsKZAAtIvvCrlcNN6\"}}}]}"` | getRecurrences | `[{"recurrenceId": "RR1026652320240821lab77511abf", "status": "APROVADA", "reasonCode": null, "reason": null}]` | R14, R15 | derived |
| `"{\"cobsr\":[{\"idRec\":\"RR1234567820240115abcdefghijk\",\"txid\":\"3136957d93134f2184b369e8f1c0729d\",\"status\":\"ATIVA\",\"atualizacao\":[{\"status\":\"ATIVA\",\"data\":\"2024-08-20T12:34:21.300Z\"}],\"tentativas\":[{\"dataLiquidacao\":\"2024-08-20\",\"tipo\":\"AGND\",\"status\":\"SOLICITADA\",\"endToEndId\":\"E12345678202406201221abcdef12345\"}],\"valor\":{\"original\":\"100.00\"}}]}"` | getCharges | `[{"recurrenceId": "RR1234567820240115abcdefghijk", "txid": "3136957d93134f2184b369e8f1c0729d", "status": "ATIVA", "amount": "100.00", "reasonCode": null, "reason": null}]` | R14, R16 | derived |

## Pontos em aberto

1. **Campos deixados de fora (DEC-415):** `recebedor.convenio`, `tributo` e o endereço do devedor. Quem precisa os junta ao JSON.
2. **Dias das novas tentativas.** A especificação lida só dá o nome `PERMITE_3R_7D`; as regras estão no regulamento do Pix, que não foi lido. Nenhuma função calcula esses dias.
