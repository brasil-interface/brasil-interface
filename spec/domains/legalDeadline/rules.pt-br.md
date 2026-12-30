# Prazos legais (`legalDeadline`)

> Catálogo (gerado, não editar): família `calendar` · `legalDeadline.getAdministrativeDueDate` (official, read), `legalDeadline.getCivilDueDate` (official, read), `legalDeadline.getCriminalDueDate` (consensus, read), `legalDeadline.getUrgentCriminalDueDate` (consensus, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Diz em que dia vence um prazo em dias. Cada função segue uma lei: `getCivilDueDate` o CPC e a CLT (dias úteis), `getCriminalDueDate` e `getUrgentCriminalDueDate` o CPP (dias corridos), `getAdministrativeDueDate` a Lei 9.784/1999 (dias corridos). A biblioteca conhece os feriados nacionais e estaduais e os dias sem expediente que a lei federal fixa. Feriado municipal, ponto facultativo e suspensão por ato do tribunal mudam de lugar para lugar: quem chama os passa em `closedDays`. O resultado ajuda a conferir a conta e não substitui a leitura do ato do tribunal.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `lei-13105-2015` | Lei 13.105/2015 (CPC) | 1 | art. 216, 219, 220, 224 | read | Dias úteis, recesso e regra do dia do começo e do vencimento |
| `decreto-lei-5452-1943` | Decreto-Lei 5.452/1943 (CLT) | 1 | art. 775, 775-A | read | A mesma conta no processo do trabalho |
| `decreto-lei-3689-1941` | Decreto-Lei 3.689/1941 (CPP) | 1 | art. 798, 798-A | read | Dias corridos, prorrogação e recesso com exceções |
| `lei-1408-1951` | Lei 1.408/1951 | 1 | art. 3; art. 5 | read | Prazo que começa ou vence no sábado; dias sem expediente no foro |
| `decreto-lei-8292-1945` | Decreto-Lei 8.292/1945 | 1 | art. 1 | read | 8 de dezembro, Dia da Justiça |
| `lei-5010-1966` | Lei 5.010/1966 | 1 | art. 62 | read | Feriados da Justiça Federal e dos Tribunais Superiores |
| `stf-sumula-310` | STF, Súmula 310 | 2 | texto | read | Começo do prazo depois de intimação na sexta-feira. Lida em cópia do JurisWay: o site do STF recusa acesso automático |
| `lei-9784-1999` | Lei 9.784/1999 | 1 | art. 66, 67 | read | Processo administrativo federal |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `legalDeadline.getCivilDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null`, `federalCourt: bool = false` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |
| `legalDeadline.getCriminalDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null`, `federalCourt: bool = false` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |
| `legalDeadline.getUrgentCriminalDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null`, `federalCourt: bool = false` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |
| `legalDeadline.getAdministrativeDueDate` | calendar | `(date: date, days: int, closedDays: list<date>, options?) -> date` | `uf: uf = null` | `invalid_input`, `invalid_argument`, `unsupported`, `out_of_range` |

## Normalização

Datas não são aparadas (C-SIG-10, DEC-262).

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `legalDeadline.R1` | `date` é um dia que existe, `AAAA-MM-DD`. Outro valor gera `invalid_input` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | C-SIG-10 | convention | n/a |
| `legalDeadline.R2` | `days` é um inteiro de 1 em diante. Outro valor gera `invalid_argument` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | DEC-404 | convention | n/a |
| `legalDeadline.R3` | `closedDays` lista os dias sem expediente que a biblioteca não conhece. Cada item é um dia que existe, `AAAA-MM-DD`; a ordem não importa e pode haver repetição. Um valor que não é lista, ou um item errado, gera `invalid_argument`. Esses dias valem como feriado | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | DEC-405 | convention | n/a |
| `legalDeadline.R4` | `date` é o dia do começo: o dia em que a lei considera feita a intimação, a publicação ou a ciência. Ele nunca entra na conta, e o dia do vencimento entra. A função não muda `date`, nem quando não é dia útil | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | `lei-13105-2015` art. 224; `decreto-lei-3689-1941` art. 798 § 1; `lei-9784-1999` art. 66 | official | read |
| `legalDeadline.R5` | É dia útil forense o dia útil de `date.isBusinessDay` que não é terça-feira de Carnaval (47 dias antes da Páscoa), nem 8 de dezembro, nem está em `closedDays` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate | `lei-13105-2015` art. 216; `lei-1408-1951` art. 5; `decreto-lei-8292-1945` art. 1 | official | read |
| `legalDeadline.R6` | Com `federalCourt`, também não são dias úteis forenses: de 20 de dezembro a 6 de janeiro; da quarta-feira da Semana Santa ao Domingo de Páscoa; a segunda-feira de Carnaval; 11 de agosto; 1º e 2 de novembro. Vale para a Justiça Federal e os Tribunais Superiores | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate | `lei-5010-1966` art. 62 | official | read |
| `legalDeadline.R7` | O prazo cível conta só os dias úteis forenses depois de `date`, fora do recesso de R8. Vence no dia de número `days` | getCivilDueDate | `lei-13105-2015` art. 219, 224; `decreto-lei-5452-1943` art. 775 | official | read |
| `legalDeadline.R8` | De 20 de dezembro a 20 de janeiro, inclusive, o prazo fica suspenso: nenhum dia conta, e ele não começa nem vence ali. `getUrgentCriminalDueDate` conta sem a suspensão, para as exceções do art. 798-A: réu preso, Lei Maria da Penha e medida urgente | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate | `lei-13105-2015` art. 220; `decreto-lei-5452-1943` art. 775-A; `decreto-lei-3689-1941` art. 798-A | official | read |
| `legalDeadline.R9` | Com `uf`, os feriados do estado também valem, como em `date.isBusinessDay`. UF desconhecida gera `invalid_argument`. UF com feriado em espera gera `unsupported` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | `date.isBusinessDay`, C-NORM-9, DEC-57 | convention | n/a |
| `legalDeadline.R10` | O prazo penal começa no primeiro dia útil forense depois de `date`, fora do recesso de R8. Esse é o dia 1 | getCriminalDueDate, getUrgentCriminalDueDate | `stf-sumula-310` texto; `lei-1408-1951` art. 3 | consensus | read |
| `legalDeadline.R11` | Do dia 1 em diante contam todos os dias, menos os do recesso de R8. Se o dia de número `days` não é dia útil forense, o prazo vence no próximo que é, fora do recesso | getCriminalDueDate, getUrgentCriminalDueDate | `decreto-lei-3689-1941` art. 798; `lei-1408-1951` art. 3 | official | read |
| `legalDeadline.R12` | O prazo administrativo conta todos os dias depois de `date`, sem suspensão. Se o dia de número `days` não é dia útil de `date.isBusinessDay` ou está em `closedDays`, vence no próximo dia útil que não está | getAdministrativeDueDate | `lei-9784-1999` art. 66, 67 | official | read |
| `legalDeadline.R13` | As regras de hoje valem para qualquer ano: a conta, os dias sem expediente de R5 e R6 e o recesso de R8. Só os feriados de `date` seguem a vigência deles | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | DEC-406 | convention | n/a |
| `legalDeadline.R14` | Vencimento depois de 9999-12-31 gera `out_of_range` | getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate | `date.addBusinessDays` | convention | n/a |

## Casos de borda

- Publicação no Diário da Justiça eletrônico: a data de publicação é o primeiro dia útil depois da disponibilização (CPC, art. 224 § 2º). Quem chama passa a data de publicação.
- Dia com expediente menor ou sistema fora do ar: conta no meio do prazo cível, mas adia o começo e o vencimento (CPC, art. 224 § 1º). Como a função não muda `date` (R4), quem chama adia `date` antes de chamar quando cai no começo, e põe o dia em `closedDays` quando cai no vencimento.
- Prazo em dobro: quem chama dobra `days`.
- Prazo em horas, meses ou anos: fora.
- Prazo material, como prescrição e decadência: fora. O CPC, art. 219, parágrafo único, só vale para prazo processual.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
|---|---|---|---|---|
| `"2026-03-02", 15, []` | getCivilDueDate | `"2026-03-23"` | R7 | derived |
| `"2026-03-02", 15, ["2026-03-19"]` | getCivilDueDate | `"2026-03-24"` | R3, R7 | derived |
| `"2026-02-16", 1, []` | getCivilDueDate | `"2026-02-18"` | R5 | derived |
| `"2026-02-13", 1, [], {"federalCourt": true}` | getCivilDueDate | `"2026-02-18"` | R6 | derived |
| `"2026-12-07", 1, []` | getCivilDueDate | `"2026-12-09"` | R5 | derived |
| `"2026-07-08", 1, [], {"uf": "SP"}` | getCivilDueDate | `"2026-07-10"` | R9 | derived |
| `"2025-12-19", 5, []` | getCivilDueDate | `"2026-01-27"` | R8 | derived |
| `"2026-12-10", 15, []` | getCivilDueDate | `"2027-02-02"` | R8 | derived |
| `"2026-03-06", 5, []` | getCriminalDueDate | `"2026-03-13"` | R10 | derived |
| `"2026-03-05", 3, []` | getCriminalDueDate | `"2026-03-09"` | R11 | derived |
| `"2025-12-17", 5, []` | getCriminalDueDate | `"2026-01-23"` | R8 | derived |
| `"2025-12-17", 5, []` | getUrgentCriminalDueDate | `"2025-12-22"` | R8 | derived |
| `"2026-03-02", 10, []` | getAdministrativeDueDate | `"2026-03-12"` | R12 | derived |
| `"2026-03-06", 10, []` | getAdministrativeDueDate | `"2026-03-16"` | R12 | derived |
| `"2026-04-11", 10, []` | getAdministrativeDueDate | `"2026-04-22"` | R12 | derived |
| `"2026-03-02", 10, ["2026-03-12", "2026-03-13"]` | getAdministrativeDueDate | `"2026-03-16"` | R3, R12 | derived |
| `"2025-12-19", 5, []` | getAdministrativeDueDate | `"2025-12-24"` | R12 | derived |

## Pontos em aberto

1. **Regras antigas (DEC-406).** Um prazo de antes do CPC de 2015, ou de antes da Lei 14.365/2022 no penal, seguia outra conta.
2. **Processo administrativo estadual e municipal.** Cada ente tem a sua lei. `getAdministrativeDueDate` só vale onde a conta é a da Lei 9.784/1999.
3. **Súmula 310.** O texto veio de uma cópia, porque o site do STF recusou a leitura automática.
