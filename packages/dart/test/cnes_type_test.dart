import 'package:brasil_interface/cnes_type.dart' as cnes_type;
import 'package:test/test.dart';

void main() {
  test('accepts 1- or 2-digit codes in the table with optional trim', () {
    expect(cnes_type.isValid('01'), isTrue);
    expect(cnes_type.isValid('02'), isTrue);
    expect(cnes_type.isValid('22'), isTrue);
    expect(cnes_type.isValid('73'), isTrue);
    expect(cnes_type.isValid('85'), isTrue);
    expect(cnes_type.isValid('1'), isTrue);
    expect(cnes_type.isValid('2'), isTrue);
    expect(cnes_type.isValid('4'), isTrue);
    expect(cnes_type.isValid('5'), isTrue);
    expect(cnes_type.isValid('7'), isTrue);
    expect(cnes_type.isValid(' 01 '), isTrue);
    expect(cnes_type.isValid('\n73\n'), isTrue);
    expect(cnes_type.isValid(' 1 '), isTrue);
    expect(cnes_type.isValid('01'.padRight(256)), isTrue);
    expect(cnes_type.isValid('1'.padRight(256)), isTrue);
  });

  test(
    'rejects unknown codes, wrong shapes, non-ASCII digits, and over cap',
    () {
      for (final bad in [
        '00',
        '03',
        '06',
        '99',
        '0',
        '3',
        '6',
        '9',
        '',
        '   ',
        '001',
        '0 1',
        '1a',
        'A1',
        '01.',
        '０１',
        '٠١',
        '１',
        '01'.padRight(257),
        '${'01'.padRight(256)}😀',
      ]) {
        expect(cnes_type.isValid(bad), isFalse, reason: 'input: "$bad"');
        expect(cnes_type.get(bad), isNull, reason: 'input: "$bad"');
      }
    },
  );

  test('get returns canonical 2-digit code and verbatim description', () {
    final posto = cnes_type.get('01');
    expect(posto?.code, '01');
    expect(posto?.description, 'POSTO DE SAUDE');

    final postoPadded = cnes_type.get('1');
    expect(postoPadded?.code, '01');
    expect(postoPadded?.description, 'POSTO DE SAUDE');

    final hospital = cnes_type.get('7');
    expect(hospital?.code, '07');
    expect(hospital?.description, 'HOSPITAL ESPECIALIZADO');

    final trimmed = cnes_type.get(' 5 ');
    expect(trimmed?.code, '05');
    expect(trimmed?.description, 'HOSPITAL GERAL');

    final consultorio = cnes_type.get('22');
    expect(consultorio?.code, '22');
    expect(consultorio?.description, 'CONSULTORIO ISOLADO');

    final imunizacao = cnes_type.get('85');
    expect(imunizacao?.code, '85');
    expect(imunizacao?.description, 'CENTRO DE IMUNIZACAO');
  });

  test('list returns all 39 records in ascending code order', () {
    final items = cnes_type.list();
    expect(items, hasLength(39));
    expect(items.first.code, '01');
    expect(items.first.description, 'POSTO DE SAUDE');
    expect(items.last.code, '85');
    expect(items.last.description, 'CENTRO DE IMUNIZACAO');

    for (var i = 1; i < items.length; i++) {
      expect(items[i].code.compareTo(items[i - 1].code), greaterThan(0));
    }

    for (final item in items) {
      expect(cnes_type.get(item.code)?.description, item.description);
    }

    items.clear();
    expect(cnes_type.list(), hasLength(39));
  });
}
