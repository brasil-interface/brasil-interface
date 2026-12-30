import 'package:brasil_interface/cte_key.dart' as cte_key;
import 'package:test/test.dart';

const _valid = '35260747300005000101570010000000011000000010';
const _mdfe = '35260747300005000101580010000000011000000014';
const _nfe = '35260747300005000101550010000000011000000013';
const _spaced = '3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010';
const _wrongDv = '35260747300005000101570010000000011000000019';

cte_key.CteKeyInput _fields({
  String uf = '35',
  String yearMonth = '2026-07',
  String issuer = '47300005000101',
  String model = '57',
  String series = '1',
  String number = '1',
  String emissionType = '1',
  String numericCode = '00000001',
}) => cte_key.CteKeyInput(
  uf: uf,
  yearMonth: yearMonth,
  issuer: issuer,
  model: model,
  series: series,
  number: number,
  emissionType: emissionType,
  numericCode: numericCode,
);

Matcher _error(
  cte_key.ErrorKind kind,
  String fn,
  String rule, {
  String? field,
}) => throwsA(
  isA<cte_key.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.function, 'function', fn)
      .having((e) => e.rule, 'rule', rule)
      .having((e) => e.field, 'field', field),
);

void main() {
  test('accepts its own key and refuses a wrong digit, another model and a '
      'value over 256 characters', () {
    expect(cte_key.isValid(_valid), isTrue);
    expect(cte_key.isValid(_wrongDv), isFalse);
    expect(cte_key.isValid(_mdfe), isFalse);
    expect(cte_key.isValid(_nfe), isFalse);
    expect(cte_key.isValid('1' * 257), isFalse);
  });

  test('formats and parses without checking the digit (R9, R10)', () {
    expect(cte_key.format(_valid), _spaced);
    expect(
      cte_key.format(_wrongDv),
      '3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0019',
    );
    expect(cte_key.parse(' ${cte_key.format(_wrongDv)} '), _wrongDv);
  });

  test('names the rule each wrong shape breaks: length R1, a symbol R2, a '
      'letter in a digit position R4, a model R5', () {
    const fn = 'cteKey.parse';
    const invalid = cte_key.ErrorKind.invalidInput;
    expect(
      () => cte_key.parse(_valid.substring(1)),
      _error(invalid, fn, 'cteKey.R1'),
    );
    expect(() => cte_key.parse(''), _error(invalid, fn, 'cteKey.R1'));
    expect(() => cte_key.parse('1' * 257), _error(invalid, fn, 'cteKey.R1'));
    expect(
      () => cte_key.parse(_valid.replaceFirst('3526', '35-26')),
      _error(invalid, fn, 'cteKey.R2'),
    );
    expect(
      () => cte_key.parse('A${_valid.substring(1)}'),
      _error(invalid, fn, 'cteKey.R4'),
    );
    expect(() => cte_key.parse(_nfe), _error(invalid, fn, 'cteKey.R5'));
  });

  test('parses to the 44-character canonical form (R10)', () {
    expect(cte_key.parse(_spaced), _valid);
    expect(cte_key.parse(_wrongDv), _wrongDv);
  });

  test('reads the fields of a valid key, with the year read as 20AA (R6, '
      'R7, R8)', () {
    final info = cte_key.getInfo(_valid);
    expect(info.uf, '35');
    expect(info.yearMonth, '2026-07');
    expect(info.issuer, '47300005000101');
    expect(info.model, '57');
    expect(info.series, '001');
    expect(info.number, '000000001');
    expect(info.emissionType, '1');
    expect(info.numericCode, '00000001');
    expect(info.checkDigit, '0');
  });

  test('getInfo throws invalid_check_digit (R6) for a wrong check digit and '
      'invalid_input for a wrong model', () {
    expect(
      () => cte_key.getInfo(_wrongDv),
      _error(
        cte_key.ErrorKind.invalidCheckDigit,
        'cteKey.getInfo',
        'cteKey.R6',
      ),
    );
    expect(
      () => cte_key.getInfo(_nfe),
      _error(cte_key.ErrorKind.invalidInput, 'cteKey.getInfo', 'cteKey.R5'),
    );
  });

  test('builds the key of each model with its own emission types, and '
      'computes the digit (R5, R6, R16)', () {
    expect(cte_key.build(_fields()), _valid);
    expect(
      cte_key
          .getInfo(cte_key.build(_fields(model: '64', emissionType: '2')))
          .model,
      '64',
    );
    expect(
      cte_key
          .getInfo(cte_key.build(_fields(model: '67', emissionType: '5')))
          .model,
      '67',
    );
  });

  test('takes the CNPJ or CPF of the issuer, masked or not (R14)', () {
    String issuerOf(String issuer) =>
        cte_key.getInfo(cte_key.build(_fields(issuer: issuer))).issuer;

    expect(issuerOf('47.300.005/0001-01'), '47300005000101');
    expect(issuerOf('12.abc.345/01de-35'), '12ABC34501DE35');
    expect(issuerOf('172.868.097-25'), '00017286809725');
    expect(issuerOf('00017286809725'), '00017286809725');
  });

  test('refuses the first wrong field with its rule and name (R5, R12 to '
      'R17)', () {
    const fn = 'cteKey.build';
    const invalid = cte_key.ErrorKind.invalidArgument;
    final cases = <(cte_key.CteKeyInput, String, String)>[
      (_fields(uf: '20'), 'uf', 'cteKey.R12'),
      (_fields(yearMonth: '2008-12'), 'yearMonth', 'cteKey.R13'),
      (_fields(yearMonth: '2026-13'), 'yearMonth', 'cteKey.R13'),
      (_fields(issuer: '00000000000000'), 'issuer', 'cteKey.R14'),
      (_fields(issuer: '00117286809725'), 'issuer', 'cteKey.R14'),
      (_fields(model: '55'), 'model', 'cteKey.R5'),
      (_fields(model: 'toString'), 'model', 'cteKey.R5'),
      (_fields(series: '1000'), 'series', 'cteKey.R15'),
      (_fields(number: '000'), 'number', 'cteKey.R15'),
      (_fields(emissionType: '2'), 'emissionType', 'cteKey.R16'),
      (_fields(emissionType: ''), 'emissionType', 'cteKey.R16'),
      (_fields(emissionType: '13'), 'emissionType', 'cteKey.R16'),
      (_fields(numericCode: '1'), 'numericCode', 'cteKey.R17'),
      (_fields(series: '1000', number: '0'), 'series', 'cteKey.R15'),
    ];
    for (final (input, field, rule) in cases) {
      expect(
        () => cte_key.build(input),
        _error(invalid, fn, rule, field: field),
      );
    }
  });
}
