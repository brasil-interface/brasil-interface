import 'package:brasil_interface/payroll.dart' as payroll;
import 'package:test/test.dart';

Matcher _error(
  payroll.ErrorKind kind,
  String rule, {
  String? field,
  String? function,
}) {
  var m = isA<payroll.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.rule, 'rule', rule);
  if (field != null) {
    m = m.having((e) => e.field, 'field', field);
  }
  if (function != null) {
    m = m.having((e) => e.function, 'function', function);
  }
  return throwsA(m);
}

void main() {
  test('calculateInss computes progressive contributions and ceiling', () {
    final zero = payroll.calculateInss(
      const payroll.InssInput(grossSalary: '0', month: '2026-06'),
    );
    expect(zero.contribution, '0.00');
    expect(zero.contributionBase, '0.00');
    expect(zero.ceiling, '8475.55');
    expect(zero.effectiveRate, '0.00');
    expect(zero.act, 'Portaria Interministerial MPS/MF nº 13/2026');

    final minWage = payroll.calculateInss(
      const payroll.InssInput(grossSalary: '1621.00', month: '2026-01'),
    );
    expect(minWage.contribution, '121.57');
    expect(minWage.effectiveRate, '7.50');

    final mid = payroll.calculateInss(
      const payroll.InssInput(grossSalary: '6000.00', month: '2026-06'),
    );
    expect(mid.contribution, '641.50');
    expect(mid.effectiveRate, '10.69');

    final capped = payroll.calculateInss(
      const payroll.InssInput(grossSalary: '10000.00', month: '2026-12'),
    );
    expect(capped.contribution, '988.07');
    expect(capped.contributionBase, '8475.55');
    expect(capped.effectiveRate, '9.88');
  });

  test('calculateInss validates decimal, month, and table availability', () {
    expect(
      () => payroll.calculateInss(
        const payroll.InssInput(grossSalary: '-1.00', month: '2026-06'),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R1',
        field: 'grossSalary',
        function: 'payroll.calculateInss',
      ),
    );
    expect(
      () => payroll.calculateInss(
        const payroll.InssInput(grossSalary: '10.123', month: '2026-06'),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R1',
        field: 'grossSalary',
      ),
    );
    expect(
      () => payroll.calculateInss(
        const payroll.InssInput(grossSalary: '5000.00', month: '2026-13'),
      ),
      _error(payroll.ErrorKind.invalidArgument, 'payroll.R2', field: 'month'),
    );
    expect(
      () => payroll.calculateInss(
        const payroll.InssInput(grossSalary: '5000.00', month: '2027-01'),
      ),
      _error(payroll.ErrorKind.outOfRange, 'payroll.R3'),
    );
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2027-01',
          inss: '500.00',
        ),
      ),
      _error(payroll.ErrorKind.outOfRange, 'payroll.R3'),
    );
  });

  test(
    'calculateIrpf applies simplified discount, deductions, and reduction',
    () {
      final fullReduction = payroll.calculateIrpf(
        const payroll.IrpfInput(grossSalary: '5000.00', month: '2026-06'),
      );
      expect(fullReduction.toString(), contains('IrpfResult'));
      expect(
        payroll
            .calculateInss(
              const payroll.InssInput(grossSalary: '5000.00', month: '2026-06'),
            )
            .toString(),
        contains('InssResult'),
      );
      expect(
        payroll
            .calculateFgts(const payroll.FgtsInput(grossSalary: '5000.00'))
            .toString(),
        contains('FgtsResult'),
      );
      expect(
        payroll
            .calculateSalary(
              const payroll.SalaryInput(
                grossSalary: '5000.00',
                month: '2026-06',
              ),
            )
            .toString(),
        contains('SalaryResult'),
      );
      expect(
        payroll
            .calculateIrpf(
              const payroll.IrpfInput(grossSalary: '0.00', month: '2026-06'),
            )
            .taxableBase,
        '0.00',
      );
      expect(fullReduction.tax, '0.00');
      expect(fullReduction.taxBeforeReduction, '312.89');
      expect(fullReduction.reduction, '312.89');
      expect(fullReduction.taxableBase, '4392.80');
      expect(fullReduction.deductionUsed, '607.20');
      expect(fullReduction.usedSimplified, isTrue);

      final fading = payroll.calculateIrpf(
        const payroll.IrpfInput(grossSalary: '6000.00', month: '2026-06'),
      );
      expect(fading.tax, '385.11');
      expect(fading.taxBeforeReduction, '564.86');
      expect(fading.reduction, '179.75');
      expect(fading.usedSimplified, isFalse);

      final withLegal = payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '4000.00',
          month: '2026-06',
          inss: '374.16',
          dependents: 1,
          alimony: '100.00',
          otherDeductions: '50.00',
        ),
      );
      expect(withLegal.deductionUsed, '713.75');
      expect(withLegal.usedSimplified, isFalse);
      expect(withLegal.taxableBase, '3286.25');
      expect(withLegal.tax, '0.00');

      final high = payroll.calculateIrpf(
        const payroll.IrpfInput(grossSalary: '10000.00', month: '2026-06'),
      );
      expect(high.tax, '1569.55');
      expect(high.reduction, '0.00');

      final fadeRounding = payroll.calculateIrpf(
        const payroll.IrpfInput(grossSalary: '7000.00', month: '2026-06'),
      );
      expect(fadeRounding.taxBeforeReduction, '801.36');
      expect(fadeRounding.reduction, '46.60');
      expect(fadeRounding.tax, '754.76');
    },
  );

  test('calculateIrpf rejects negative dependents and invalid deductions', () {
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2026-06',
          dependents: -1,
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R5',
        field: 'dependents',
      ),
    );
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2026-06',
          inss: 'bad',
        ),
      ),
      _error(payroll.ErrorKind.invalidArgument, 'payroll.R1', field: 'inss'),
    );
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2026-06',
          alimony: 'bad',
        ),
      ),
      _error(payroll.ErrorKind.invalidArgument, 'payroll.R1', field: 'alimony'),
    );
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2026-06',
          otherDeductions: 'bad',
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R1',
        field: 'otherDeductions',
      ),
    );
  });

  test('calculateFgts supports standard and apprentice categories', () {
    final standard = payroll.calculateFgts(
      const payroll.FgtsInput(grossSalary: '6000.00'),
    );
    expect(standard.deposit, '480.00');
    expect(standard.rate, '8.00');
    expect(standard.act, 'Lei nº 8.036/1990, art. 15');

    final apprentice = payroll.calculateFgts(
      const payroll.FgtsInput(grossSalary: '1621.00', category: 'apprentice'),
    );
    expect(apprentice.deposit, '32.42');
    expect(apprentice.rate, '2.00');

    expect(
      () => payroll.calculateFgts(
        const payroll.FgtsInput(grossSalary: '1621.00', category: 'unknown'),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R6',
        field: 'category',
      ),
    );
  });

  test('calculateSalary combines INSS, IRRF, net salary, and FGTS', () {
    final res = payroll.calculateSalary(
      const payroll.SalaryInput(grossSalary: '6000.00', month: '2026-06'),
    );
    expect(res.grossSalary, '6000.00');
    expect(res.inss, '641.50');
    expect(res.irpf, '385.11');
    expect(res.netSalary, '4973.39');
    expect(res.fgts, '480.00');

    final apprentice = payroll.calculateSalary(
      const payroll.SalaryInput(
        grossSalary: '1621',
        month: '2026-06',
        fgtsCategory: 'apprentice',
      ),
    );
    expect(apprentice.grossSalary, '1621.00');
    expect(apprentice.inss, '121.57');
    expect(apprentice.irpf, '0.00');
    expect(apprentice.netSalary, '1499.43');
    expect(apprentice.fgts, '32.42');
  });

  test('calculateIrpf validates deductions before table lookup', () {
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2027-01',
          dependents: -1,
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R5',
        field: 'dependents',
        function: 'payroll.calculateIrpf',
      ),
    );
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2027-01',
          alimony: 'bad',
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R1',
        field: 'alimony',
        function: 'payroll.calculateIrpf',
      ),
    );
    expect(
      () => payroll.calculateIrpf(
        const payroll.IrpfInput(
          grossSalary: '5000.00',
          month: '2027-01',
          otherDeductions: 'bad',
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R1',
        field: 'otherDeductions',
        function: 'payroll.calculateIrpf',
      ),
    );
  });

  test('calculateSalary attributes all errors to calculateSalary', () {
    expect(
      () => payroll.calculateSalary(
        const payroll.SalaryInput(
          grossSalary: '6000.00',
          month: '2026-06',
          fgtsCategory: 'unknown',
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R6',
        field: 'fgtsCategory',
        function: 'payroll.calculateSalary',
      ),
    );
    expect(
      () => payroll.calculateSalary(
        const payroll.SalaryInput(
          grossSalary: '6000.00',
          month: '2027-01',
          fgtsCategory: 'unknown',
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R6',
        field: 'fgtsCategory',
        function: 'payroll.calculateSalary',
      ),
    );
    expect(
      () => payroll.calculateSalary(
        const payroll.SalaryInput(grossSalary: '6000.00', month: '2027-01'),
      ),
      _error(
        payroll.ErrorKind.outOfRange,
        'payroll.R3',
        function: 'payroll.calculateSalary',
      ),
    );
    expect(
      () => payroll.calculateSalary(
        const payroll.SalaryInput(
          grossSalary: '6000.00',
          month: '2027-01',
          dependents: -1,
        ),
      ),
      _error(
        payroll.ErrorKind.invalidArgument,
        'payroll.R5',
        field: 'dependents',
        function: 'payroll.calculateSalary',
      ),
    );
  });

  test('model toString outputs include field values', () {
    const input = payroll.InssInput(grossSalary: '100.00', month: '2026-01');
    expect(input.toString(), contains('100.00'));
    const irpfInput = payroll.IrpfInput(
      grossSalary: '100.00',
      month: '2026-01',
    );
    expect(irpfInput.toString(), contains('100.00'));
    const fgtsInput = payroll.FgtsInput(grossSalary: '100.00');
    expect(fgtsInput.toString(), contains('100.00'));
    const salaryInput = payroll.SalaryInput(
      grossSalary: '100.00',
      month: '2026-01',
    );
    expect(salaryInput.toString(), contains('100.00'));
  });
}
