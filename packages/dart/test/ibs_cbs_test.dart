import 'package:brasil_interface/ibs_cbs.dart' as ibs_cbs;
import 'package:brasil_interface/src/respond.dart';
import 'package:test/test.dart';

Matcher _isInvalidInput(String fn) => isA<ibs_cbs.BrasilInterfaceException>()
    .having((e) => e.kind, 'kind', ibs_cbs.ErrorKind.invalidInput)
    .having((e) => e.function, 'function', fn)
    .having((e) => e.rule, 'rule', 'ibsCbs.R1');

void main() {
  test('effectiveRate applies reduction and HALF_EVEN rounding', () {
    expect(ibs_cbs.effectiveRate(9000, 0), 9000);
    expect(ibs_cbs.effectiveRate(9000, 600000), 3600);
    expect(ibs_cbs.effectiveRate(3, 500000), 2);
    expect(ibs_cbs.effectiveRate(5, 500000), 2);
    expect(ibs_cbs.effectiveRate(9000, 1000000), 0);
    expect(ibs_cbs.effectiveRate(1000000, 0), 1000000);
  });

  test('effectiveRate rejects out-of-range rates', () {
    for (final (nominal, reduction) in [
      (-1, 0),
      (1000001, 0),
      (0, -1),
      (0, 1000001),
    ]) {
      expect(
        () => ibs_cbs.effectiveRate(nominal, reduction),
        throwsA(_isInvalidInput('ibsCbs.effectiveRate')),
      );
    }
  });

  test('calculate computes taxes and totals without overflow', () {
    final a = ibs_cbs.calculate(
      const ibs_cbs.IbsCbsInput(
        baseCents: 100000,
        cbsRate: 9000,
        ibsUfRate: 1000,
        ibsMunRate: 0,
        reductionRate: 0,
      ),
    );
    expect(a.cbsCents, 900);
    expect(a.ibsUfCents, 100);
    expect(a.ibsMunCents, 0);
    expect(a.ibsTotalCents, 100);
    expect(a.totalCents, 1000);

    final b = ibs_cbs.calculate(
      const ibs_cbs.IbsCbsInput(
        baseCents: 100000,
        cbsRate: 88000,
        ibsUfRate: 110000,
        ibsMunRate: 67000,
        reductionRate: 600000,
      ),
    );
    expect(b.cbsCents, 3520);
    expect(b.ibsUfCents, 4400);
    expect(b.ibsMunCents, 2680);
    expect(b.ibsTotalCents, 7080);
    expect(b.totalCents, 10600);

    final large = ibs_cbs.calculate(
      const ibs_cbs.IbsCbsInput(
        baseCents: 10000000000000,
        cbsRate: 9000,
        ibsUfRate: 1000,
        ibsMunRate: 0,
        reductionRate: 0,
      ),
    );
    expect(large.cbsCents, 90000000000);
    expect(large.ibsUfCents, 10000000000);
    expect(large.ibsMunCents, 0);
    expect(large.ibsTotalCents, 10000000000);
    expect(large.totalCents, 100000000000);
  });

  test('calculate rejects out-of-range base or rates', () {
    for (final (base, cbs, uf, mun, red) in [
      (-1, 9000, 1000, 0, 0),
      (100000, -1, 1000, 0, 0),
      (100000, 9000, 1000001, 0, 0),
      (100000, 9000, 1000, -1, 0),
      (100000, 9000, 1000, 0, 1000001),
    ]) {
      expect(
        () => ibs_cbs.calculate(
          ibs_cbs.IbsCbsInput(
            baseCents: base,
            cbsRate: cbs,
            ibsUfRate: uf,
            ibsMunRate: mun,
            reductionRate: red,
          ),
        ),
        throwsA(_isInvalidInput('ibsCbs.calculate')),
      );
    }
  });

  test('calculate registry rejects unknown fields', () {
    final reply = respond('{"fn":"ibsCbs.calculate","args":[{"extra":1}]}');
    expect(reply, contains('error'));
  });
}
