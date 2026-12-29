import 'package:brasil_interface/mdfe_key.dart' as mdfe_key;
import 'package:test/test.dart';

const _valid = '35260747300005000101580010000000011000000014';
const _cte = '35260747300005000101570010000000011000000010';
const _nfe = '35260747300005000101550010000000011000000013';
const _spaced = '3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014';
const _wrongDv = '35260747300005000101580010000000011000000015';

mdfe_key.MdfeKeyInput _fields({
  String uf = '35',
  String yearMonth = '2026-07',
  String issuer = '47300005000101',
  String series = '1',
  String number = '1',
  String emissionType = '1',
  String numericCode = '00000001',
}) => mdfe_key.MdfeKeyInput(
  uf: uf,
  yearMonth: yearMonth,
  issuer: issuer,
  series: series,
  number: number,
  emissionType: emissionType,
  numericCode: numericCode,
);

Matcher _error(
  mdfe_key.ErrorKind kind,
  String fn,
  String rule, {
  String? field,
}) => throwsA(
  isA<mdfe_key.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.function, 'function', fn)
      .having((e) => e.rule, 'rule', rule)
      .having((e) => e.field, 'field', field),
);

void main() {
  test('accepts its own key and refuses a wrong digit, another model and a '
      'value over 256 characters', () {
    expect(mdfe_key.isValid(_valid), isTrue);
    expect(mdfe_key.isValid(_wrongDv), isFalse);
    expect(mdfe_key.isValid(_cte), isFalse);
    expect(mdfe_key.isValid(_nfe), isFalse);
    expect(mdfe_key.isValid('1' * 257), isFalse);
  });

  test('formats and parses without checking the digit (R9, R10)', () {
    expect(mdfe_key.format(_valid), _spaced);
    expect(
      mdfe_key.format(_wrongDv),
      '3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0015',
    );
    expect(mdfe_key.parse(' ${mdfe_key.format(_wrongDv)} '), _wrongDv);
  });

  test('names the rule each wrong shape breaks: length R1, a symbol R2, a '
      'letter in a digit position R4, a model R5', () {
    const fn = 'mdfeKey.parse';
    const invalid = mdfe_key.ErrorKind.invalidInput;
    expect(
      () => mdfe_key.parse(_valid.substring(1)),
      _error(invalid, fn, 'mdfeKey.R1'),
    );
    expect(() => mdfe_key.parse(''), _error(invalid, fn, 'mdfeKey.R1'));
    expect(() => mdfe_key.parse('1' * 257), _error(invalid, fn, 'mdfeKey.R1'));
    expect(
      () => mdfe_key.parse(_valid.replaceFirst('3526', '35-26')),
      _error(invalid, fn, 'mdfeKey.R2'),
    );
    expect(
      () => mdfe_key.parse('A${_valid.substring(1)}'),
      _error(invalid, fn, 'mdfeKey.R4'),
    );
    expect(() => mdfe_key.parse(_cte), _error(invalid, fn, 'mdfeKey.R5'));
  });

  test('parses to the 44-character canonical form (R10)', () {
    expect(mdfe_key.parse(_spaced), _valid);
    expect(mdfe_key.parse(_wrongDv), _wrongDv);
  });

  test('reads the fields of a valid key, with the year read as 20AA (R6, '
      'R7, R8)', () {
    final info = mdfe_key.getInfo(_valid);
    expect(info.uf, '35');
    expect(info.yearMonth, '2026-07');
    expect(info.issuer, '47300005000101');
    expect(info.model, '58');
    expect(info.series, '001');
    expect(info.number, '000000001');
    expect(info.emissionType, '1');
    expect(info.numericCode, '00000001');
    expect(info.checkDigit, '4');
  });

  test('getInfo throws invalid_check_digit (R6) for a wrong check digit and '
      'invalid_input for a wrong model', () {
    expect(
      () => mdfe_key.getInfo(_wrongDv),
      _error(
        mdfe_key.ErrorKind.invalidCheckDigit,
        'mdfeKey.getInfo',
        'mdfeKey.R6',
      ),
    );
    expect(
      () => mdfe_key.getInfo(_cte),
      _error(mdfe_key.ErrorKind.invalidInput, 'mdfeKey.getInfo', 'mdfeKey.R5'),
    );
  });

  test('builds the key and computes the digit, with emission types 1 to 3 '
      '(R6, R16)', () {
    expect(mdfe_key.build(_fields()), _valid);
    expect(
      mdfe_key.getInfo(mdfe_key.build(_fields(emissionType: '3'))).emissionType,
      '3',
    );
  });

  test('takes the CNPJ or CPF of the issuer, masked or not (R14)', () {
    String issuerOf(String issuer) => mdfe_key
        .getInfo(mdfe_key.build(_fields(issuer: issuer, emissionType: '3')))
        .issuer;

    expect(issuerOf('47.300.005/0001-01'), '47300005000101');
    expect(issuerOf('12.abc.345/01de-35'), '12ABC34501DE35');
    expect(issuerOf('172.868.097-25'), '00017286809725');
    expect(issuerOf('00017286809725'), '00017286809725');
  });

  test('takes a CPF in the series 920 to 969 (R18)', () {
    final key = mdfe_key.build(_fields(issuer: '17286809725', series: '920'));
    expect(mdfe_key.getInfo(key).series, '920');
  });

  test('refuses the first wrong field with its rule and name (R12 to R18)', () {
    const fn = 'mdfeKey.build';
    const invalid = mdfe_key.ErrorKind.invalidArgument;
    final cases = <(mdfe_key.MdfeKeyInput, String, String)>[
      (_fields(uf: '20'), 'uf', 'mdfeKey.R12'),
      (_fields(yearMonth: '2011-12'), 'yearMonth', 'mdfeKey.R13'),
      (_fields(yearMonth: '2026-00'), 'yearMonth', 'mdfeKey.R13'),
      (_fields(issuer: '00000000000000'), 'issuer', 'mdfeKey.R14'),
      (_fields(series: '1000'), 'series', 'mdfeKey.R15'),
      (_fields(number: '000'), 'number', 'mdfeKey.R15'),
      (_fields(emissionType: '4'), 'emissionType', 'mdfeKey.R16'),
      (_fields(numericCode: '1'), 'numericCode', 'mdfeKey.R17'),
      (_fields(number: '0', numericCode: 'x'), 'number', 'mdfeKey.R15'),
      (_fields(issuer: '17286809725'), 'series', 'mdfeKey.R18'),
      (_fields(series: '920'), 'series', 'mdfeKey.R18'),
      (_fields(series: '969'), 'series', 'mdfeKey.R18'),
    ];
    for (final (input, field, rule) in cases) {
      expect(
        () => mdfe_key.build(input),
        _error(invalid, fn, rule, field: field),
      );
    }
  });
}
