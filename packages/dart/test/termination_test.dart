import 'package:brasil_interface/termination.dart' as termination;
import 'package:test/test.dart';

termination.TerminationInput _input({
  String grossSalary = '3000.00',
  String admissionDate = '2024-01-15',
  String terminationDate = '2026-06-15',
  String terminationType = 'dismissal_without_cause',
  String noticeMode = 'indemnified',
  int? expiredVacationPeriods,
  String? fgtsBalance,
}) => termination.TerminationInput(
  grossSalary: grossSalary,
  admissionDate: admissionDate,
  terminationDate: terminationDate,
  terminationType: terminationType,
  noticeMode: noticeMode,
  expiredVacationPeriods: expiredVacationPeriods,
  fgtsBalance: fgtsBalance,
);

Matcher _error(String fn, String rule, String field) => throwsA(
  isA<termination.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', termination.ErrorKind.invalidArgument)
      .having((e) => e.function, 'function', fn)
      .having((e) => e.rule, 'rule', rule)
      .having((e) => e.field, 'field', field),
);

void main() {
  test('dismissal without cause with indemnified notice (R2-R7)', () {
    final res = termination.calculate(_input(fgtsBalance: '7200.00'));
    expect(res.salaryBalance, '1500.00');
    expect(res.noticeDays, 36);
    expect(res.noticePay, '3600.00');
    expect(res.thirteenthProportional, '1750.00');
    expect(res.proportionalVacation, '1500.00');
    expect(res.proportionalVacationThird, '500.00');
    expect(res.expiredVacation, '0.00');
    expect(res.expiredVacationThird, '0.00');
    expect(res.totalGross, '8850.00');
    expect(res.fgtsFine, '2880.00');
  });

  test('mutual agreement with indemnified notice pays 50% notice and 20% '
      'FGTS fine', () {
    final res = termination.calculate(
      _input(terminationType: 'mutual_agreement', fgtsBalance: '7200.00'),
    );
    expect(res.noticeDays, 36);
    expect(res.noticePay, '1800.00');
    expect(res.thirteenthProportional, '1750.00');
    expect(res.proportionalVacation, '1500.00');
    expect(res.proportionalVacationThird, '500.00');
    expect(res.totalGross, '7050.00');
    expect(res.fgtsFine, '1440.00');
  });

  test('resignation with worked notice rounds proportional vacation third '
      'half-up', () {
    final res = termination.calculate(
      _input(
        terminationType: 'resignation',
        noticeMode: 'worked',
        fgtsBalance: '7200.00',
      ),
    );
    expect(res.salaryBalance, '1500.00');
    expect(res.noticeDays, 30);
    expect(res.noticePay, '0.00');
    expect(res.thirteenthProportional, '1500.00');
    expect(res.proportionalVacation, '1250.00');
    expect(res.proportionalVacationThird, '416.67');
    expect(res.totalGross, '4666.67');
    expect(res.fgtsFine, '0.00');
  });

  test('dismissal for cause zeroes notice, 13th, vacation and FGTS fine', () {
    final res = termination.calculate(
      _input(
        terminationType: 'dismissal_for_cause',
        noticeMode: 'waived',
        fgtsBalance: '7200.00',
      ),
    );
    expect(res.salaryBalance, '1500.00');
    expect(res.noticeDays, 0);
    expect(res.noticePay, '0.00');
    expect(res.thirteenthProportional, '0.00');
    expect(res.proportionalVacation, '0.00');
    expect(res.proportionalVacationThird, '0.00');
    expect(res.totalGross, '1500.00');
    expect(res.fgtsFine, '0.00');
  });

  test('caps notice at 90 days, salary balance at 30 days, and includes '
      'expired vacation and optional defaults', () {
    final res = termination.calculate(
      _input(
        grossSalary: '3000',
        admissionDate: '2000-02-29',
        terminationDate: '2026-01-31',
        noticeMode: 'worked',
        expiredVacationPeriods: 1,
      ),
    );
    expect(res.salaryBalance, '3000.00');
    expect(res.noticeDays, 90);
    expect(res.noticePay, '0.00');
    expect(res.expiredVacation, '3000.00');
    expect(res.expiredVacationThird, '1000.00');
    expect(res.fgtsFine, '0.00');
  });

  test('handles same-year admission, leap-year February, and 15-day avos '
      'threshold', () {
    final res = termination.calculate(
      _input(
        grossSalary: '2400.5',
        admissionDate: '2024-02-01',
        terminationDate: '2024-03-16',
        terminationType: 'resignation',
        noticeMode: 'waived',
      ),
    );
    expect(res.salaryBalance, '1280.27');
    expect(res.thirteenthProportional, '400.08');
    expect(res.proportionalVacation, '400.08');
    expect(res.proportionalVacationThird, '133.36');
  });

  test('handles termination day earlier than admission day in month', () {
    // Admission 2024-01-20, resignation/worked 2025-03-10:
    // anniv 2025-01-20 -> months = 2 - 1 = 1, remDays = 18 >= 15 -> avosVac = 2
    // 13th: Jan (31), Feb (28) >= 15, Mar (10) < 15 -> avos13 = 2
    final res = termination.calculate(
      _input(
        admissionDate: '2024-01-20',
        terminationDate: '2025-03-10',
        terminationType: 'resignation',
        noticeMode: 'worked',
      ),
    );
    expect(res.salaryBalance, '1000.00');
    expect(res.thirteenthProportional, '500.00');
    expect(res.proportionalVacation, '500.00');
    expect(res.proportionalVacationThird, '166.67');
    expect(res.totalGross, '2166.67');
  });

  test('uses inclusive days for vacation fraction and same-month worked '
      'days', () {
    final fifteen = termination.calculate(
      _input(
        admissionDate: '2026-03-10',
        terminationDate: '2026-03-24',
        terminationType: 'resignation',
        noticeMode: 'worked',
      ),
    );
    expect(fifteen.salaryBalance, '1500.00');
    expect(fifteen.thirteenthProportional, '250.00');
    expect(fifteen.proportionalVacation, '250.00');

    final fourteen = termination.calculate(
      _input(
        admissionDate: '2026-03-10',
        terminationDate: '2026-03-23',
        terminationType: 'resignation',
        noticeMode: 'worked',
      ),
    );
    expect(fourteen.salaryBalance, '1400.00');
    expect(fourteen.thirteenthProportional, '0.00');
    expect(fourteen.proportionalVacation, '0.00');
  });

  test('pays full 30-day salary balance for full February only', () {
    final prior = termination.calculate(
      _input(
        admissionDate: '2025-01-10',
        terminationDate: '2026-02-28',
        terminationType: 'resignation',
        noticeMode: 'worked',
      ),
    );
    expect(prior.salaryBalance, '3000.00');

    final sameFull = termination.calculate(
      _input(
        admissionDate: '2024-02-01',
        terminationDate: '2024-02-29',
        terminationType: 'resignation',
        noticeMode: 'worked',
      ),
    );
    expect(sameFull.salaryBalance, '3000.00');

    final samePartial = termination.calculate(
      _input(
        admissionDate: '2026-02-10',
        terminationDate: '2026-02-28',
        terminationType: 'resignation',
        noticeMode: 'worked',
      ),
    );
    expect(samePartial.salaryBalance, '1900.00');
  });

  test('projects notice across year boundary and service anniversary', () {
    // Admission 2024-01-15, dismissal_without_cause/indemnified 2026-12-20:
    // yrs=2, noticeDays=36, effEnd=2027-01-25 (effYrs=3).
    // 13th: 2026-01..2026-12 (12) + 2027-01 (25 days -> 1) = 13 avos.
    // Vacation: anniv=2027-01-15, remDays=11 < 15, +(3-2)*12 = 12 avos.
    final res = termination.calculate(_input(terminationDate: '2026-12-20'));
    expect(res.noticeDays, 36);
    expect(res.thirteenthProportional, '3250.00');
    expect(res.proportionalVacation, '3000.00');
    expect(res.proportionalVacationThird, '1000.00');
  });

  test('formats input and result with toString', () {
    final inp = _input(expiredVacationPeriods: 2, fgtsBalance: '100.00');
    final res = termination.calculate(inp);
    expect(inp.toString(), contains('TerminationInput('));
    expect(res.toString(), contains('TerminationResult('));
  });

  test('rejects invalid inputs with exact rules and fields (R1, R2)', () {
    const fn = 'termination.calculate';
    final cases = <(termination.TerminationInput, String, String)>[
      (_input(grossSalary: '-1.00'), 'termination.R1', 'grossSalary'),
      (_input(grossSalary: '10.123'), 'termination.R1', 'grossSalary'),
      (_input(admissionDate: '2026-02-30'), 'termination.R1', 'admissionDate'),
      (
        _input(terminationDate: 'not-a-date'),
        'termination.R1',
        'terminationDate',
      ),
      (
        _input(admissionDate: '2026-06-15', terminationDate: '2024-01-15'),
        'termination.R1',
        'terminationDate',
      ),
      (
        _input(terminationType: 'retirement'),
        'termination.R2',
        'terminationType',
      ),
      (_input(noticeMode: 'partial'), 'termination.R2', 'noticeMode'),
      (
        _input(expiredVacationPeriods: -1),
        'termination.R1',
        'expiredVacationPeriods',
      ),
      (_input(fgtsBalance: '01.00'), 'termination.R1', 'fgtsBalance'),
    ];
    for (final (inp, rule, field) in cases) {
      expect(() => termination.calculate(inp), _error(fn, rule, field));
    }
  });
}
