import 'package:brasil_interface/freight.dart' as freight;
import 'package:brasil_interface/src/respond.dart';
import 'package:test/test.dart';

freight.FreightResult _calculate({
  String date = '2026-10-15',
  String table = 'A',
  String cargo = 'granel_solido',
  int axles = 7,
  String distanceKm = '300',
  String? emptyReturnKm,
}) => freight.calculate(
  freight.FreightInput(
    date: date,
    table: table,
    cargo: cargo,
    axles: axles,
    distanceKm: distanceKm,
    emptyReturnKm: emptyReturnKm,
  ),
);

Matcher _throws(freight.ErrorKind kind, String rule, [String? field]) =>
    throwsA(
      isA<freight.BrasilInterfaceException>()
          .having((e) => e.kind, 'kind', kind)
          .having((e) => e.function, 'function', 'freight.calculate')
          .having((e) => e.rule, 'rule', rule)
          .having((e) => e.field, 'field', field),
    );

void main() {
  test('gives the floor and the coefficients used (R6)', () {
    final result = _calculate();
    expect(result.floor, '3289.82');
    expect(result.ccd, '8.2316');
    expect(result.cc, '820.34');
    expect(result.axles, 7);
    expect(result.act, 'Portaria SUROC nº 22/2026');
    expect(result.validFrom, '2026-09-30');
    expect(result.validUntil, '2027-01-06');
  });

  test('adds 92% of the distance cost of an empty return (R6)', () {
    expect(_calculate(emptyReturnKm: '300').floor, '5561.74');
    expect(_calculate(emptyReturnKm: '0').floor, '3289.82');
  });

  test('rounds a tie up (R7)', () {
    expect(_calculate(axles: 3, distanceKm: '30').floor, '709.91');
  });

  test('uses the next lower axle column (R4)', () {
    expect(_calculate(axles: 8).axles, 7);
    expect(_calculate(axles: 9).axles, 9);
    expect(_calculate(axles: 12).axles, 9);
    expect(_calculate(table: 'B', axles: 3).axles, 4);
    expect(_calculate(cargo: 'carga_granel_pressurizada').axles, 6);
  });

  test('covers the first and the last day of the table (R3)', () {
    expect(_calculate(date: '2026-09-30').floor, '3289.82');
    expect(_calculate(date: '2027-01-06').floor, '3289.82');
    for (final date in ['2026-09-29', '2027-07-21']) {
      expect(
        () => _calculate(date: date),
        _throws(freight.ErrorKind.outOfRange, 'freight.R3'),
      );
    }
  });

  test('refuses a day that does not exist (R1)', () {
    expect(
      () => _calculate(date: '2026-02-30'),
      _throws(freight.ErrorKind.invalidInput, 'freight.R1'),
    );
  });

  test('refuses a bad field (R2, R4, R5)', () {
    const kind = freight.ErrorKind.invalidArgument;
    for (final distance in ['0', '0.000', '', '1.', '1.2345', '1234567']) {
      expect(
        () => _calculate(distanceKm: distance),
        _throws(kind, 'freight.R2', 'distanceKm'),
      );
    }
    expect(
      () => _calculate(emptyReturnKm: '-1'),
      _throws(kind, 'freight.R2', 'emptyReturnKm'),
    );
    expect(() => _calculate(axles: 1), _throws(kind, 'freight.R4', 'axles'));
    expect(() => _calculate(table: 'E'), _throws(kind, 'freight.R5', 'table'));
    expect(
      () => _calculate(cargo: 'madeira'),
      _throws(kind, 'freight.R5', 'cargo'),
    );
  });

  test('the registry refuses an unknown field', () {
    final reply = respond('{"fn":"freight.calculate","args":[{"axels":7}]}');
    expect(reply, containsPair('error', containsPair('field', 'axels')));
  });
}
