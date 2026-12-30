import 'package:brasil_interface/rent.dart' as rent;
import 'package:test/test.dart';

Matcher _error(rent.ErrorKind kind, String rule) => throwsA(
  isA<rent.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.rule, 'rule', rule),
);

void main() {
  final flat = List.filled(12, '0.00');

  test('multiplies the monthly changes and rounds half up', () {
    final result = rent.adjust('1000.00', List.filled(12, '1'));
    expect(result.amount, '1126.83');
    expect(result.factor, '1.12682503');
    expect(rent.adjust('1.00', ['0.5', ...flat.sublist(1)]).amount, '1.01');
  });

  test('lowers the rent when the index falls', () {
    expect(
      rent.adjust('1000.00', ['-10', ...flat.sublist(1)]).amount,
      '900.00',
    );
  });

  test('checks the changes, then the amount, then the limit', () {
    expect(
      () => rent.adjust('x', ['x']),
      _error(rent.ErrorKind.invalidArgument, 'rent.R2'),
    );
    expect(
      () => rent.adjust('x', []),
      _error(rent.ErrorKind.invalidArgument, 'rent.R3'),
    );
    expect(
      () => rent.adjust('x', flat),
      _error(rent.ErrorKind.invalidInput, 'rent.R1'),
    );
    for (final (amount, rate) in [
      ('1000000000000.00', '-50'),
      ('999999999999.99', '0.01'),
    ]) {
      expect(
        () => rent.adjust(amount, [rate, ...flat.sublist(1)]),
        _error(rent.ErrorKind.outOfRange, 'rent.R8'),
      );
    }
  });
}
