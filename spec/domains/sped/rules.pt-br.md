# SPED (`sped`)

> Catálogo (gerado, não editar): família `payroll` · `sped.checkStructure` (consensus, cited)

Verificação estrutural offline de arquivos texto delimitados por `|` da **EFD-ICMS/IPI antes da assinatura digital** (`0000`, `x990`, `9900`, `9990`, `9999`) para detectar rejeições comuns antes do envio ao PVA. Não envia nenhum dado (DEC-702).

## Funções

| Spec id | Kind | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `sped.checkStructure` | convert | `(value: string) -> record<SpedCheckResult>` | nenhuma | `invalid_input` |

## Regras

| Regra | Enunciado | Aplica a | Fonte (id + localizador) | Proveniência | Status |
|---|---|---|---|---|---|
| `sped.R1` | A entrada deve ser uma string não vazia (nem apenas espaços); caso contrário levanta `invalid_input`. | checkStructure | DEC-702 | convention | n/a |
| `sped.R2` | Cada linha deve começar e terminar com `|` (`bad_framing`) e o primeiro campo deve ser um código de registro de 4 caracteres alfanuméricos maiúsculos (`bad_register`). Uma linha que é só `|` é `bad_framing`: um único `|` não é começo e fim ao mesmo tempo. | checkStructure | `ato-cotepe-icms-44-2018`, Anexo Único, seção 2 (estrutura de campos e delimitador pipe) | consensus | cited |
| `sped.R3` | A primeira linha deve ser o registro `0000` (`missing_opening`) e a última deve ser o registro `9999` (`missing_closing`). | checkStructure | `ato-cotepe-icms-44-2018`, registros 0000 e 9999 | consensus | cited |
| `sped.R4` | O campo `QTD_LIN` do registro `9999` deve coincidir com o total de linhas do arquivo (`line_count_mismatch`). Uma contagem (aqui, em R5 e em R6) é escrita só com dígitos: zeros à esquerda são aceitos; sinal, espaço e ponto decimal, não. | checkStructure | `ato-cotepe-icms-44-2018`, registro 9999, campo 02 (`QTD_LIN`) | consensus | cited |
| `sped.R5` | Quando presente, o campo `QTD_LIN_X` de cada registro encerrador de bloco (`x990`, incluindo `9990`) deve coincidir com o total de linhas do bloco correspondente (`block9_count_mismatch` para `9990`, `block_count_mismatch` para os demais). | checkStructure | `ato-cotepe-icms-44-2018`, registro 9990, campo 02 (`QTD_LIN_9`) | consensus | cited |
| `sped.R6` | Cada registro `9900` declara `REG_BLC` e `QTD_REG_BLC`, que deve coincidir com a contagem real (`register_count_mismatch`); registros `9900` duplicados (`duplicate_register_count`) e, quando há ao menos uma linha `9900`, registros presentes sem linha `9900` (`missing_register_count`) também são reportados. Os registros sem linha `9900` saem na ordem do código, com dígitos antes de letras. | checkStructure | `ato-cotepe-icms-44-2018`, registro 9900, campos 02 e 03 | consensus | cited |
| `sped.R7` | No registro `0000`, quando os campos 4 e 5 (`DT_INI` e `DT_FIN`, formato `DDMMAAAA`) estiverem preenchidos com 8 dígitos, devem ser datas válidas com `DT_INI <= DT_FIN` (`invalid_date_range`). | checkStructure | `ato-cotepe-icms-44-2018`, registro 0000, campos 04 e 05 | consensus | cited |
