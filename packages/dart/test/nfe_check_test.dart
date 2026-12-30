import 'package:brasil_interface/nfe_check.dart' as nfe_check;
import 'package:test/test.dart';

const _validKey = '35260747300005000101550010000000011000000013';
const _validCnpj = '47.300.005/0001-01';
const _otherCnpj = '11.222.333/0001-81';
const _validCpf = '52998224725';

Matcher _error(nfe_check.ErrorKind kind, String fn, String rule) => throwsA(
  isA<nfe_check.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.function, 'function', fn)
      .having((e) => e.rule, 'rule', rule),
);

void main() {
  test('expectedTotal computes W16-10 formula in cents (R1, R2)', () {
    expect(nfe_check.expectedTotal(10000, 500, 200, 1700), 11000);
    expect(nfe_check.expectedTotal(0, 0, 0, 0), 0);
  });

  test('expectedTotal rejects negative amounts with invalid_input (R1)', () {
    for (final args in [
      [-1, 0, 0, 0],
      [0, -1, 0, 0],
      [0, 0, -1, 0],
      [0, 0, 0, -1],
    ]) {
      expect(
        () => nfe_check.expectedTotal(args[0], args[1], args[2], args[3]),
        _error(
          nfe_check.ErrorKind.invalidInput,
          'nfeCheck.expectedTotal',
          'nfeCheck.R1',
        ),
      );
    }
  });

  test('check returns an empty list for valid fields', () {
    expect(
      nfe_check.check(_validKey, _validCnpj, '', 10000, 500, 0, 500, 10000),
      isEmpty,
    );
    expect(
      nfe_check.check(_validKey, _validCnpj, '   ', 10000, 0, 0, 0, 10000),
      isEmpty,
    );
    expect(
      nfe_check.check(_validKey, _validCnpj, _validCpf, 10000, 0, 0, 0, 10000),
      isEmpty,
    );
    expect(
      nfe_check.check(_validKey, _validCnpj, _otherCnpj, 10000, 0, 0, 0, 10000),
      isEmpty,
    );
  });

  test('check returns issues in fixed order (R3)', () {
    expect(
      nfe_check.check(
        '35260747300005000101550010000000011000000014',
        '47300005000102',
        '123',
        10000,
        0,
        0,
        0,
        9999,
      ),
      [
        'invalid_access_key',
        'invalid_issuer_cnpj',
        'invalid_recipient_document',
        'total_mismatch',
      ],
    );
    expect(nfe_check.check(_validKey, _otherCnpj, '', 10000, 0, 0, 0, 10000), [
      'issuer_key_mismatch',
    ]);
    expect(
      nfe_check.check(_validKey, '47300005000101', '', -100, 0, 0, 0, -100),
      ['negative_amount'],
    );
    expect(nfe_check.check(_validKey, '47300005000101', '', 100, 0, 0, 0, -1), [
      'negative_amount',
    ]);
  });

  test('checkItem returns an empty list for valid fields', () {
    expect(
      nfe_check.checkItem('01012100', '5102', '000', 2, 1000, 2000),
      isEmpty,
    );
    expect(nfe_check.checkItem('01012100', '5102', '102', 0, 1000, 0), isEmpty);
  });

  test('checkItem returns issues in fixed order (R4)', () {
    expect(nfe_check.checkItem('00000000', '9999', '99', 2, 1000, 2500), [
      'invalid_ncm',
      'invalid_cfop',
      'invalid_tax_situation',
      'item_total_mismatch',
    ]);
    expect(nfe_check.checkItem('01012100', '5102', '000', -1, 1000, -1000), [
      'negative_amount',
    ]);
    expect(nfe_check.checkItem('01012100', '5102', '000', 2, -1000, -2000), [
      'negative_amount',
    ]);
    expect(nfe_check.checkItem('01012100', '5102', '000', 2, 1000, -1), [
      'negative_amount',
    ]);
    const big = 1 << 40;
    expect(nfe_check.checkItem('01012100', '5102', '000', big, big, big), [
      'item_total_mismatch',
    ]);
  });
}
