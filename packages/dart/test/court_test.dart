import 'package:brasil_interface/court.dart' as court;
import 'package:test/test.dart';

void main() {
  test('finds a code with separators at any place', () {
    for (final v in ['8.26', '826', '8-26', ' 8 26 ', '8..26']) {
      expect(court.isValid(v), isTrue, reason: v);
    }
    final info = court.get('8.26')!;
    expect(
      [info.code, info.branch, info.court, info.acronym, info.name],
      ['826', '8', '26', 'TJSP', 'Tribunal de Justiça de São Paulo'],
    );
  });

  test('follows the annex order of the states', () {
    expect(court.get('6.25')?.acronym, 'TRE-SE');
    expect(court.get('6.26')?.acronym, 'TRE-SP');
  });

  test('has nothing for other codes and wrong shapes', () {
    for (final v in [
      '4.07',
      '6.90',
      '8.28',
      '9.14',
      '8/26',
      '82',
      '8260',
      '\uFF18\uFF12\uFF16',
      '',
    ]) {
      expect(court.isValid(v), isFalse, reason: v);
      expect(court.get(v), isNull, reason: v);
    }
  });

  test('counts the 256 code points before the trim', () {
    expect(court.isValid('826${' ' * 253}'), isTrue);
    expect(court.isValid('826${' ' * 254}'), isFalse);
  });

  test('lists the 107 codes in order', () {
    final codes = court.list().map((c) => c.code).toList();
    expect(codes, hasLength(107));
    expect(codes, [...codes]..sort());
  });
}
