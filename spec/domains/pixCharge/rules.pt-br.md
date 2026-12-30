# Cobrança Pix (`pixCharge`)

> Catálogo (gerado, não editar): família `payments` · `pixCharge.buildDue` (official, read), `pixCharge.buildImmediate` (official, read), `pixCharge.getLastPaymentDate` (official, read), `pixCharge.isValidTxid` (official, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Monta o corpo JSON que cria uma cobrança na API Pix, a mesma em todo PSP (banco ou instituição de pagamento). A biblioteca confere os campos antes do envio. Ela não envia nada: o endereço, o certificado e as credenciais são do contrato com o PSP, e quem envia é o seu cliente HTTP. Imediata: `PUT /cob/{txid}` ou `POST /cob`. Com vencimento: `PUT /cobv/{txid}`.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `bcb-pix-api` | BCB, API Pix 2.11.0, especificação OpenAPI | 1 | Cob, CobV; schemas; tipos de erro | read | Repositório oficial bacen/pix-api, commit ad1361cb |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `pixCharge.isValidTxid` | predicate | `(value: string) -> bool` | nenhuma | nenhum |
| `pixCharge.buildImmediate` | build | `(fields: record<ImmediateChargeInput>) -> string` com `ImmediateChargeInput = { receiver: string, amount: decimal, payerTaxId: optional<string>, payerName: optional<string>, expiration: optional<string>, message: optional<string> }` | nenhuma | `invalid_argument` |
| `pixCharge.buildDue` | build | `(fields: record<DueChargeInput>) -> string` com `DueChargeInput = { receiver: string, amount: decimal, dueDate: date, payerTaxId: string, payerName: string, validityDays: optional<string>, fineType: optional<string>, fineValue: optional<decimal>, interestType: optional<string>, interestValue: optional<decimal>, rebateType: optional<string>, rebateValue: optional<decimal>, discountType: optional<string>, discountValue: optional<decimal>, discountDate: optional<date>, message: optional<string> }` | nenhuma | `invalid_argument` |
| `pixCharge.getLastPaymentDate` | calendar | `(dueDate: date, validityDays: int, closedDays: list<date>, options?) -> date` | `uf: uf = null` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |

## Normalização

`value`, `receiver` e `payerTaxId` são aparados (C-NORM-2). Os outros campos são usados como vêm.

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `pixCharge.R1` | O txid de uma cobrança tem de 26 a 35 letras (A a Z, a a z) e dígitos, sem acento nem separador. Maiúsculas e minúsculas são diferentes. Espaços nas pontas são aparados (C-NORM-2) | isValidTxid | `bcb-pix-api` schemas TxId | official | read |
| `pixCharge.R2` | `payerName` e `message` não têm caractere de controle (U+0000 a U+001F, U+007F a U+009F) | buildImmediate, buildDue | DEC-413 | convention | n/a |
| `pixCharge.R3` | O resultado é o corpo JSON do pedido, sem espaços, com os campos na ordem dos exemplos: `calendario`, `devedor`, `valor`, `chave`, `solicitacaoPagador`. Em texto, só `"` e `\` levam `\` antes. Um campo opcional ausente ou `null` não aparece. Campo obrigatório ausente, `null` ou que não é texto gera `invalid_argument`. Com mais de um campo errado, o erro é do primeiro na ordem do tipo; onde o tipo da linguagem exige o campo, um campo ausente pode vir antes | buildImmediate, buildDue | DEC-413 | convention | n/a |
| `pixCharge.R4` | `receiver` é a chave Pix que recebe, uma que `pixKey.isValid` aceita, e vai para `chave` sem os espaços das pontas | buildImmediate, buildDue | `bcb-pix-api` schemas CobBase.chave | official | read |
| `pixCharge.R5` | `amount` é maior que zero, de 1 a 10 dígitos sem zero à esquerda e, se houver, um ponto e uma ou duas casas. Vai para `valor.original` com duas casas | buildImmediate, buildDue | `bcb-pix-api` schemas CobValor.original; erros CobOperacaoInvalida | official | read |
| `pixCharge.R6` | `payerTaxId` é um CPF ou um CNPJ que `cpf.isValid` ou `cnpj.isValid` aceita, com máscara ou sem. Vai para `devedor.cpf` ou `devedor.cnpj` sem a máscara | buildImmediate, buildDue | `bcb-pix-api` schemas PessoaFisica, PessoaJuridica | official | read |
| `pixCharge.R7` | `payerName` tem de 1 a 200 caracteres. Na cobrança imediata, `payerTaxId` e `payerName` vêm juntos ou não vêm. | buildImmediate, buildDue | `bcb-pix-api` schemas PessoaFisica, PessoaJuridica | official | read |
| `pixCharge.R8` | `expiration` é o tempo de vida em segundos, em dígitos, de 1 a 2147483647. Sem ele, vale 86400 (um dia) | buildImmediate | `bcb-pix-api` schemas CobExpiracao; erros CobOperacaoInvalida | official | read |
| `pixCharge.R9` | `message` é o texto mostrado ao pagador, de 1 a 140 caracteres. Vai para `solicitacaoPagador` | buildImmediate, buildDue | `bcb-pix-api` schemas CobBase.solicitacaoPagador | official | read |
| `pixCharge.R10` | `dueDate` é um dia que existe, `AAAA-MM-DD`. A função não tem relógio: o PSP recusa uma data anterior à da criação | buildDue | `bcb-pix-api` schemas CobDataDeVencimento | official | read |
| `pixCharge.R11` | `validityDays` é por quantos dias corridos se paga depois do vencimento, em dígitos, de 0 a 9999. Sem ele, vale 30. O teto é nosso (DEC-413) | buildDue | `bcb-pix-api` schemas CobDataDeVencimento.validadeAposVencimento | official | read |
| `pixCharge.R12` | `fineType` e `fineValue` são a multa e vêm juntos: `1` valor fixo, `2` percentual. Todo valor segue a forma de R5 e é maior que zero | buildDue | `bcb-pix-api` schemas CobVValor.multa | official | read |
| `pixCharge.R13` | `interestType` e `interestValue` são os juros e vêm juntos. Em dias corridos: `1` valor por dia, `2` percentual ao dia, `3` ao mês, `4` ao ano. Em dias úteis: `5`, `6`, `7` e `8`, na mesma ordem | buildDue | `bcb-pix-api` schemas CobVValor.juros | official | read |
| `pixCharge.R14` | `rebateType` e `rebateValue` são o abatimento e vêm juntos: `1` valor fixo, menor que `amount`; `2` percentual, menor que 100 | buildDue | `bcb-pix-api` schemas CobVValor.abatimento; erros CobVOperacaoInvalida | official | read |
| `pixCharge.R15` | `discountType` e `discountValue` são o desconto e vêm juntos: `1` valor fixo e `2` percentual, até `discountDate`; por dia de antecipação, `3` valor por dia corrido, `4` valor por dia útil, `5` percentual por dia corrido, `6` percentual por dia útil. O valor é menor que `amount`, e o percentual, menor que 100. `discountDate` só existe com `1` e `2`, em que é obrigatória, e não passa de `dueDate` | buildDue | `bcb-pix-api` schemas CobVValor.desconto; erros CobVOperacaoInvalida | official | read |
| `pixCharge.R16` | O vencimento que não é dia útil passa para o próximo dia útil. Dele se contam `validityDays` dias corridos, e se o último não é dia útil, vale o próximo que é. A cobrança se paga até esse dia, inclusive | getLastPaymentDate | `bcb-pix-api` schemas CobDataDeVencimento.validadeAposVencimento, exemplos A a G | official | read |
| `pixCharge.R17` | Dia útil é o de `date.isBusinessDay` onde está o pagador: `uf` soma os feriados do estado, e `closedDays`, os que a biblioteca não conhece, como os do município. Cada item é um dia que existe; valor que não é lista, ou item errado, gera `invalid_argument`. UF desconhecida gera `invalid_argument`, e UF com feriado em espera, `unsupported` | getLastPaymentDate | `date.isBusinessDay`, DEC-405 | convention | n/a |
| `pixCharge.R18` | `dueDate` é um dia que existe, senão gera `invalid_input`. `validityDays` é um número inteiro, 0 ou mais, senão gera `invalid_argument` | getLastPaymentDate | C-SIG-10 | convention | n/a |
| `pixCharge.R19` | Um último dia depois de 9999-12-31 gera `out_of_range` | getLastPaymentDate | C-SIG-10 | convention | n/a |

## Casos de borda

- Para criar um txid, serve um UUID sem os hífens: 32 letras e dígitos. Ele é único por CPF ou CNPJ do recebedor.
- Revisar ou cancelar: `PATCH` no mesmo endereço, só com os campos que mudam. Para cancelar, o corpo é `{"status":"REMOVIDA_PELO_USUARIO_RECEBEDOR"}`.
- O exemplo oficial escreve `modalidade` como texto. O esquema diz número inteiro, e é o que a função escreve.
- Os CNPJ de alguns exemplos oficiais têm dígito verificador errado. Os casos usam outros.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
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

## Pontos em aberto

1. **Campos deixados de fora (DEC-413):** `loc`, `infoAdicionais`, `tributo` (CBS e IBS), `retirada` (Pix Saque e Troco), `modalidadeAlteracao`, endereço do devedor e mais de uma data de desconto. Quem precisa os junta ao JSON.
2. **Valor a pagar com multa, juros e desconto.** A especificação lida não diz como arredondar nem como contar os meses. Fica com o PSP.
