# Folha de pagamento (`payroll`)

> Catálogo (gerado, não editar): família `payroll` · `payroll.calculateFgts` (official, read), `payroll.calculateInss` (consensus, cited), `payroll.calculateIrpf` (consensus, cited), `payroll.calculateSalary` (consensus, cited)

Cálculo mensal de INSS do empregado, IRRF retido na fonte (com redutor da Lei nº 15.270/2025) e depósito mensal de FGTS, usando apenas tabelas oficiais vigentes por competência (`YYYY-MM`).

## Tabelas vigentes

- **INSS 2026** (`2026-01` a `2026-12`): Portaria Interministerial MPS/MF nº 13, de 9 de janeiro de 2026. Piso R$ 1.621,00; teto R$ 8.475,55. Em 2026-12-30, a tabela de INSS de 2027 ainda não foi publicada. Competências sem tabela oficial levantam `out_of_range`.
- **IRPF 2026** (`2026-01` a `2026-12`): Lei nº 15.191/2025 (tabela progressiva, dedução por dependente de R$ 189,59 e desconto simplificado mensal de R$ 607,20) e Lei nº 15.270/2025 (redução mensal de até R$ 312,89 para rendimentos até R$ 5.000,00 e `978,62 - 0,133145 * rendimento` de R$ 5.000,01 a R$ 7.350,00).
- **FGTS**: Lei nº 8.036/1990, art. 15 (8% padrão, 2% aprendiz).

## Funções

| Spec id | Kind | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `payroll.calculateInss` | build | `(fields: record<InssInput>) -> record<InssResult>` | nenhuma | `invalid_argument`, `out_of_range` |
| `payroll.calculateIrpf` | build | `(fields: record<IrpfInput>) -> record<IrpfResult>` | nenhuma | `invalid_argument`, `out_of_range` |
| `payroll.calculateFgts` | build | `(fields: record<FgtsInput>) -> record<FgtsResult>` | nenhuma | `invalid_argument` |
| `payroll.calculateSalary` | build | `(fields: record<SalaryInput>) -> record<SalaryResult>` | nenhuma | `invalid_argument`, `out_of_range` |

## Regras

| Regra | Enunciado | Aplica a | Fonte (id + localizador) | Proveniência | Status |
|---|---|---|---|---|---|
| `payroll.R1` | Valores monetários são strings decimais não negativas com até duas casas decimais e no máximo 15 dígitos inteiros; caso contrário levanta `invalid_argument`. | calculateInss, calculateIrpf, calculateFgts, calculateSalary | DEC-700 | convention | n/a |
| `payroll.R2` | `month` deve ter o formato `YYYY-MM` com mês de `01` a `12`; caso contrário levanta `invalid_argument`. | calculateInss, calculateIrpf, calculateSalary | DEC-700 | convention | n/a |
| `payroll.R3` | Competência sem tabela oficial vigente levanta `out_of_range`, sem fallback silencioso para tabela anterior. | calculateInss, calculateIrpf, calculateSalary | DEC-700 | convention | n/a |
| `payroll.R4` | O INSS do empregado aplica as alíquotas progressivas da tabela vigente por faixa salarial, truncando cada faixa na segunda casa decimal antes da soma, limitado ao teto da competência. | calculateInss, calculateIrpf, calculateSalary | `inss-tabela-2026`, Tabela 2026 (Portaria MPS/MF nº 13/2026) | consensus | cited |
| `payroll.R5` | O IRRF escolhe automaticamente o maior valor entre as deduções legais (INSS + dependentes × 189,59 + pensão + outras deduções) e o desconto simplificado (607,20) (se forem iguais, valem as deduções legais e `usedSimplified` é `false`), aplica a tabela progressiva e depois subtrai o redutor mensal da Lei nº 15.270/2025. Cada produto (base × alíquota e 0,133145 × salário bruto) é arredondado half-up em 2 casas decimais antes da subtração (DEC-700). `dependents` é um número inteiro a partir de 0 (padrão 0); caso contrário levanta `invalid_argument`. | calculateIrpf, calculateSalary | `rfb-tabelas-irpf-2026`, Tabela progressiva mensal e tabela de redução 2026; `sipec-comunica-566295`, Exemplos 1 a 7 (arredondamento) | official | read |
| `payroll.R6` | O FGTS mensal aplica 8% (`standard`) ou 2% (`apprentice`) sobre o salário bruto, truncado na segunda casa decimal. | calculateFgts, calculateSalary | `lei-8036-1990`, art. 15, caput e § 7º | official | read |
| `payroll.R7` | `calculateSalary` combina INSS, IRRF e FGTS e retorna `netSalary = grossSalary - inss - irpf` apenas (pensão alimentícia e outras deduções não são subtraídas de `netSalary`). | calculateSalary | DEC-700 | convention | n/a |
