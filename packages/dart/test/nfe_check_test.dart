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
      nfe_check.checkItem('01012100', '5102', '000', '2.5', '10.00', 2500),
      isEmpty,
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '101', '3', '0.3333', 100),
      isEmpty,
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '102', '0', '10.00', 0),
      isEmpty,
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '2', '10.00', 2001),
      isEmpty,
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '2', '10.00', 1999),
      isEmpty,
    );
    expect(
      nfe_check.checkItem(
        '01012100',
        '5102',
        '000',
        ' \u00A02.5\t',
        '10.00',
        2500,
      ),
      isEmpty,
    );
    // HALF_EVEN tie checks: 0.5 -> 0, 1.5 -> 2, 2.5 -> 2, 0.50000001 -> 1.
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '1', '0.005', 0),
      isEmpty,
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '1', '0.015', 2),
      isEmpty,
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '1', '0.025', 2),
      isEmpty,
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '1', '0.0050000001', 1),
      isEmpty,
    );
  });

  test('checkItem returns issues in fixed order (R4)', () {
    expect(nfe_check.checkItem('00000000', '9999', '99', '2', '10.00', 2500), [
      'invalid_ncm',
      'invalid_cfop',
      'invalid_tax_situation',
      'item_total_mismatch',
    ]);
    expect(nfe_check.checkItem('01012100', '5102', '000', '2', '10.00', 2002), [
      'item_total_mismatch',
    ]);
    expect(nfe_check.checkItem('01012100', '5102', '000', '2', '10.00', 1998), [
      'item_total_mismatch',
    ]);
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '-1', '10.00', 1000),
      ['negative_amount'],
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '2', '-10.00', 2000),
      ['negative_amount'],
    );
    expect(nfe_check.checkItem('01012100', '5102', '000', '2', '10.00', -1), [
      'negative_amount',
    ]);
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '123456789012', '1', 0),
      ['negative_amount'],
    );
    expect(nfe_check.checkItem('01012100', '5102', '000', '1.12345', '1', 0), [
      'negative_amount',
    ]);
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '1', '1.12345678901', 0),
      ['negative_amount'],
    );
    expect(
      nfe_check.checkItem('01012100', '5102', '000', '1,5', '10.00', 1500),
      ['negative_amount'],
    );
    expect(
      nfe_check.checkItem(
        '01012100',
        '5102',
        '000',
        '99999999999.9999',
        '99999999999.9999999999',
        1 << 40,
      ),
      ['item_total_mismatch'],
    );
  });
}
