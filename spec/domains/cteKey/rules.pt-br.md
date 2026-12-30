# Chave de acesso do CT-e (`cteKey`)

> Catálogo (gerado, não editar): família `fiscal-keys` · `cteKey.build` (official, read), `cteKey.format` (official, read), `cteKey.getInfo` (official, read), `cteKey.isValid` (official, read), `cteKey.parse` (official, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

A chave de acesso identifica um documento de transporte eletrônico. Tem o mesmo leiaute de 44 caracteres e o mesmo dígito verificador da chave da NF-e (`nfeKey`), que aceita qualquer modelo. Aqui o modelo tem de ser `57` (CT-e), `64` (GTV-e) ou `67` (CT-e OS). A partir de julho de 2026 a raiz e a ordem do CNPJ do emitente podem ter letras.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `cte-moc-400` | MOC CT-e 4.00, Visão Geral | 1 | §2.1.4, §7.3, §7.4, regra L03, p. 46 | read | Leiaute da chave, cálculo do dígito e validação da chave pela SEFAZ. O exemplo do §7.3 usa uma chave de modelo 55 |
| `cte-moc-400-anexo-i` | MOC CT-e, Anexo I: leiaute | 1 | campos do grupo ide | read | Tamanho e valores de série, número, tipo de emissão e código numérico |
| `nfe-ntcj-2025-001` | Nota Técnica Conjunta 2025.001 (CNPJ alfanumérico) | 1 | §5 | read | Vale para CT-e, CT-e OS e GTV-e também. Dá a regex e o cálculo com letras |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `cteKey.isValid` | predicate | `(value: string) -> bool` | nenhuma | nenhum |
| `cteKey.format` | format | `(value: string) -> string` | nenhuma | `invalid_input` |
| `cteKey.parse` | parse | `(value: string) -> string` | nenhuma | `invalid_input` |
| `cteKey.getInfo` | inspect | `(value: string) -> record<CteKeyInfo>` com `CteKeyInfo = { uf: string, yearMonth: string, issuer: string, model: string, series: string, number: string, emissionType: string, numericCode: string, checkDigit: string }` | nenhuma | `invalid_input`, `invalid_check_digit` |
| `cteKey.build` | build | `(fields: record<CteKeyInput>) -> string` com `CteKeyInput = { uf: string, yearMonth: string, issuer: string, model: string, series: string, number: string, emissionType: string, numericCode: string }` | nenhuma | `invalid_argument` |

## Normalização

Valem C-NORM-1 a C-NORM-8. Separador: só o espaço ASCII (R2). Letras viram maiúsculas (R3) e só cabem nas posições 7 a 18 (R4). Forma canônica: 44 caracteres sem espaços. Máscara: grupos de quatro.

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `cteKey.R1` | Depois da normalização o valor tem exatamente 44 caracteres | isValid, format, parse, getInfo | `cte-moc-400` §2.1.4 (tabela de campos: 2+4+14+2+3+9+1+8+1) | official | read |
| `cteKey.R2` | O único separador é o espaço ASCII. Qualquer outro caractere torna o valor inválido | isValid, format, parse, getInfo | C-NORM-3, C-NORM-4 | convention | n/a |
| `cteKey.R3` | Letras ASCII viram maiúsculas antes de qualquer outra verificação | isValid, format, parse, getInfo | C-NORM-5 | convention | n/a |
| `cteKey.R4` | As posições 1-6 e 19-44 são dígitos ASCII. As posições 7-18 são `A`-`Z` ou `0`-`9` ASCII. Regex `[0-9]{6}[A-Z0-9]{12}[0-9]{26}` | isValid, format, parse, getInfo | `nfe-ntcj-2025-001` §5 (regex da chave) | official | read |
| `cteKey.R5` | O modelo (posições 21-22) é `57` (CT-e), `64` (GTV-e) ou `67` (CT-e OS). Uma chave de outro modelo não é uma chave de CT-e | all | `cte-moc-400` regra L03, p. 46 (Rejeição 236, modelo diferente de 57/67/64) | official | read |
| `cteKey.R6` | Dígito verificador: tome as posições 1-43; troque cada caractere pelo código ASCII menos 48; multiplique a partir da posição mais à direita pelos pesos 2, 3, … 9, e recomece em 2; s = Σ; r = s mod 11; dv = 0 se r < 2, senão 11 − r. A posição 44 tem de ser igual a dv | isValid, getInfo, build | `cte-moc-400` §7.3; `nfe-ntcj-2025-001` §5 "Cálculo do DV da Chave de Acesso" | official | read |
| `cteKey.R7` | Campos por posição: uf 1-2 (cUF); yearMonth 3-6 (AAMM); issuer 7-20; model 21-22; series 23-25; number 26-34; emissionType 35; numericCode 36-43; checkDigit 44 | getInfo, build | `cte-moc-400` §2.1.4 | official | read |
| `cteKey.R8` | `yearMonth` lê AAMM como ano `20AA` e mês `MM`, então `2607` dá `2026-07` | getInfo, build | `nfeKey.getInfo` | convention | n/a |
| `cteKey.R9` | `format` agrupa os 44 caracteres de quatro em quatro, separados por um espaço | format | `nfeKey.format` | convention | n/a |
| `cteKey.R10` | `parse` devolve a forma canônica de um valor que satisfaz R1 a R5. Não verifica R6 | parse | C-NORM-6, C-SIG-2 | convention | n/a |
| `cteKey.R11` | `build` junta os campos na ordem de R7, preenche `issuer`, `series` e `number` com zeros à esquerda e calcula a posição 44 por R6. Verifica os campos nesta ordem: `uf`, `yearMonth`, `issuer`, `model`, `series`, `number`, `emissionType`, `numericCode`. Todos são texto e obrigatórios. Um campo ausente ou que não é texto gera `invalid_argument` com esta regra. Os campos não são aparados, exceto `issuer`, que segue a normalização de `cnpj`/`cpf` | build | C-ERR-3, C-SIG-12 | convention | n/a |
| `cteKey.R12` | Em `build`, `uf` é um dos 27 códigos de UF do IBGE, com dois dígitos: 11, 12, 13, 14, 15, 16, 17, 21, 22, 23, 24, 25, 26, 27, 28, 29, 31, 32, 33, 35, 41, 42, 43, 50, 51, 52, 53 | build | `cte-moc-400` §7.4; regra L03, p. 46 (UF inválida) | official | read |
| `cteKey.R13` | Em `build`, `yearMonth` é `AAAA-MM`, com ano de 2009 a 2099 e mês de 01 a 12. A SEFAZ recusa também um ano depois do atual; `build` não lê o relógio (C-SIG-8), então quem chama confere isso | build | `cte-moc-400` regra L03, p. 46 (ano < 2009, mês 0 ou > 12) | official | read |
| `cteKey.R14` | Em `build`, `issuer` é um CNPJ aceito por `cnpj.isValid`, ou um CPF aceito por `cpf.isValid`, com ou sem máscara. Um CPF ocupa 14 posições, com três zeros à esquerda, e também é aceito já nessa forma. O CNPJ é testado primeiro. Só zeros é recusado | build | `cte-moc-400` §2.1.6 (CPF com zeros à esquerda); regra L03, p. 46 (CNPJ/CPF zerado ou inválido) | official | read |
| `cteKey.R15` | Em `build`, `series` tem de 1 a 3 dígitos ASCII e `number` de 1 a 9 dígitos ASCII, com ou sem zeros à esquerda. `number` não pode ser zero | build | `cte-moc-400-anexo-i` campos serie e nCT (ER34, ER32); `cte-moc-400` regra L03, p. 46 (número zerado) | official | read |
| `cteKey.R16` | Em `build`, `emissionType` é um dos tipos de emissão do leiaute: no modelo 57: 1, 3, 4, 5, 7 ou 8; no 64: 1, 2, 7 ou 8; no 67: 1, 5, 7 ou 8 | build | `cte-moc-400-anexo-i` campo tpEmis de cada modelo (D19, D27, D15) | official | read |
| `cteKey.R17` | Em `build`, `numericCode` tem exatamente 8 dígitos ASCII. Quem emite o sorteia: a função não gera um | build | `cte-moc-400-anexo-i` campo cCT (ER41) | official | read |

Exemplo oficial (§7.3): os 43 primeiros caracteres `5206043300991100250655012000000780026730161` dão s = 644, r = 644 mod 11 = 6 e dv = 5. O exemplo é de modelo 55, então serve para conferir R6 e não R5. Um exemplo de CT-e: `35260747300005000101570010000000011000000010`.

## Casos de borda

- Uma chave de NF-e, mesmo com o dígito certo, é inválida aqui (R5).
- Texto vazio, tamanho errado e mais de 256 caracteres: inválidos (R1).
- Hífen ou ponto no lugar do espaço: inválido (R2).
- Resto 0 ou 1 dá dígito 0 (R6).
- Emitente pessoa física: o CPF aparece com três zeros à esquerda, e `getInfo` devolve os 14 caracteres (R7, R14).

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
|---|---|---|---|---|
| `"35260747300005000101570010000000011000000010"` | isValid | `true` | R1, R4, R5, R6 | derived |
| `"35260747300005000101570010000000011000000011"` | isValid | `false` | R6 | derived |
| `"35260712ABC34501DE35570010000000011100000005"` | isValid | `true` | R4, R6 | derived |
| `"35260700017286809725579200000000011100000009"` | isValid | `true` | R4, R6 | derived |
| `"3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"` | isValid | `true` | R2 | convention |
| `"35260747300005000101550010000000011000000013"` | isValid | `false` | R5 | derived |
| `"52060433009911002506550120000007800267301615"` | isValid | `false` | R5, R6 | derived |
| `"35260747300005000101580010000000011000000014"` | isValid | `false` | R5 | derived |
| `"35260747300005000101570010000000011000000010"` | format | `"3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"` | R1, R5, R9 | convention |
| `"3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"` | parse | `"35260747300005000101570010000000011000000010"` | R2, R10 | convention |
| `"35260747300005000101570010000000011000000011"` | parse | `"35260747300005000101570010000000011000000011"` | R10 | convention |
| `"35260747300005000101570010000000011000000010"` | getInfo | `{"uf": "35", "yearMonth": "2026-07", "issuer": "47300005000101", "model": "57", "series": "001", "number": "000000001", "emissionType": "1", "numericCode": "00000001", "checkDigit": "0"}` | R6, R7, R8 | derived |
| `"35260747300005000101570010000000011000000011"` | getInfo | `invalid_check_digit` | R6 | derived |
| `{"uf": "35", "yearMonth": "2026-07", "issuer": "47300005000101", "model": "57", "series": "001", "number": "000000001", "emissionType": "1", "numericCode": "00000001"}` | build | `"35260747300005000101570010000000011000000010"` | R6, R7, R8, R11 | derived |
| `{"uf": "35", "yearMonth": "2026-07", "issuer": "47300005000101", "model": "57", "series": "1", "number": "1", "emissionType": "1", "numericCode": "00000001"}` | build | `"35260747300005000101570010000000011000000010"` | R11, R15 | derived |
| `{"uf": "35", "yearMonth": "2026-07", "issuer": "172.868.097-25", "model": "57", "series": "920", "number": "000000001", "emissionType": "1", "numericCode": "10000000"}` | build | `"35260700017286809725579200000000011100000009"` | R14 | derived |

## Pontos em aberto

1. **`isValid` só olha tamanho, alfabeto, modelo e dígito (DEC-400).** A regra L03, p. 46 da SEFAZ recusa também UF, ano, mês, número, tipo de emissão e CNPJ ou CPF inválidos. `build` aplica essas checagens; `isValid` não, para ficar igual a `nfeKey` (DEC-103).
2. **CPF e série.** O Anexo I manda usar as séries 920 a 969 para pessoa física com inscrição estadual, mas nenhuma regra de validação do CT-e recusa outra série. `build` não cruza os dois campos (no MDF-e a recusa existe: `mdfeKey.R18`).
