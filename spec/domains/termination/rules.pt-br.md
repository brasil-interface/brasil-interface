# Verbas rescisórias (`termination`)

> Catálogo (gerado, não editar): família `payroll` · `termination.calculate` (official, read)

Auxílio de cálculo discriminado de verbas rescisórias CLT para quatro modalidades consolidadas (`dismissal_without_cause`, `dismissal_for_cause`, `resignation`, `mutual_agreement`). **Não constitui aconselhamento jurídico**; não cobre convenções coletivas, decisões judiciais, estabilidades, médias de remuneração variável nem retenções tributárias (DEC-701).

No pedido de demissão com aviso não trabalhado (`indemnified`/`waived`), `noticePay` retorna `0.00` e não desconta o aviso prévio do empregado (CLT art. 487, § 2º).

## Funções

| Spec id | Kind | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `termination.calculate` | build | `(fields: record<TerminationInput>) -> record<TerminationResult>` | nenhuma | `invalid_argument` |

## Regras

| Regra | Enunciado | Aplica a | Fonte (id + localizador) | Proveniência | Status |
|---|---|---|---|---|---|
| `termination.R1` | Valores monetários (`grossSalary`, `fgtsBalance`) são strings decimais não negativas com até 2 casas decimais e no máximo 15 dígitos inteiros; datas são ISO `YYYY-MM-DD` com `terminationDate >= admissionDate`; `expiredVacationPeriods` é inteiro não negativo. | calculate | DEC-701 | convention | n/a |
| `termination.R2` | `terminationType` deve ser `dismissal_without_cause`, `dismissal_for_cause`, `resignation` ou `mutual_agreement`; `noticeMode` deve ser `worked`, `indemnified` ou `waived`. | calculate | `clt-1943`, arts. 477, 484-A e 487 | official | read |
| `termination.R3` | Saldo de salário: mês integral trabalhado (incluindo fevereiro até o último dia 28 ou 29) paga 30/30 (`grossSalary`); mês incompleto paga `(grossSalary / 30) * diasTrabalhados` (limitado a 30), arredondado half-up (escolha nossa, DEC-701). | calculate | `clt-1943`, art. 64 | official | read |
| `termination.R4` | Aviso prévio proporcional: `0` dias na justa causa; `30` dias no pedido de demissão; `min(90, 30 + 3 * anosCompletos)` na dispensa sem justa causa e no acordo (Lei nº 12.506/2011). Quando `noticeMode == "indemnified"`, paga 100% na dispensa sem justa causa e 50% no acordo (CLT art. 484-A), projetando os dias no tempo de serviço. | calculate | `lei-12506-2011`, art. 1º; `clt-1943`, art. 484-A e art. 487, § 1º | official | read |
| `termination.R5` | 13º salário proporcional (`0.00` na justa causa): 1/12 por mês com fração >= 15 dias desde janeiro do ano de `terminationDate` (ou de `admissionDate`, se posterior) até o fim projetado do aviso indenizado, somando eventual mês projetado no ano seguinte (pode exceder 12/12 quando o aviso cruza para janeiro e o 13º do ano anterior ainda não foi pago). | calculate | `lei-4090-1962`, art. 1º, §§ 1º e 2º | official | read |
| `termination.R6` | Férias proporcionais (`0.00` na justa causa) e férias vencidas acrescidas de 1/3 constitucional: 1/12 por mês do período aquisitivo em curso (fração >= 15 dias conta 1/12), mais `expiredVacationPeriods * grossSalary` e 1/3 sobre cada parcela. O mês do período aquisitivo começa no dia da admissão, contado sempre da data de admissão; se o mês não tem esse dia, começa no dia 1º do mês seguinte (DEC-804). | calculate | `clt-1943`, arts. 130, 146 e 147; `lei-810-1949`, arts. 1º a 3º; `lei-10406-2002`, art. 132, § 3º | official | read |
| `termination.R7` | Multa do FGTS: 40% sobre `fgtsBalance` na dispensa sem justa causa, 20% no acordo (CLT art. 484-A) e 0% nas demais modalidades. `totalGross` soma todas as parcelas salariais/indenizatórias (exceto `fgtsFine`). | calculate | `lei-8036-1990`, art. 18, § 1º; `clt-1943`, art. 484-A, I, "b" | official | read |
