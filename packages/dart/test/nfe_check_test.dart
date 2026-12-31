import 'package:brasil_interface/nfe_check.dart' as nfe_check;
import 'package:brasil_interface/src/respond.dart';
import 'package:test/test.dart';

const _validKey = '35260747300005000101550010000000011000000013';
const _validCnpj = '47.300.005/0001-01';
const _otherCnpj = '11.222.333/0001-81';
const _validCpf = '52998224725';

nfe_check.NfeCheckInput _input({
  String accessKey = _validKey,
  String issuerCnpj = _validCnpj,
  String recipientDocument = '',
  int productsTotalCents = 10000,
  int discountCents = 0,
  int icmsDesonCents = 0,
  int additionsCents = 0,
  int invoiceTotalCents = 10000,
}) => nfe_check.NfeCheckInput(
  accessKey: accessKey,
  issuerCnpj: issuerCnpj,
  recipientDocument: recipientDocument,
  productsTotalCents: productsTotalCents,
  discountCents: discountCents,
  icmsDesonCents: icmsDesonCents,
  additionsCents: additionsCents,
  invoiceTotalCents: invoiceTotalCents,
);

nfe_check.NfeCheckItemInput _item({
  String ncmCode = '01012100',
  String cfopCode = '5102',
  String taxSituation = '000',
  String quantity = '2',
  String unitPrice = '10.00',
  int itemTotalCents = 2000,
}) => nfe_check.NfeCheckItemInput(
  ncmCode: ncmCode,
  cfopCode: cfopCode,
  taxSituation: taxSituation,
  quantity: quantity,
  unitPrice: unitPrice,
  itemTotalCents: itemTotalCents,
);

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
      nfe_check.check(_input(discountCents: 500, additionsCents: 500)),
      isEmpty,
    );
    expect(nfe_check.check(_input(recipientDocument: '   ')), isEmpty);
    expect(nfe_check.check(_input(recipientDocument: _validCpf)), isEmpty);
    expect(nfe_check.check(_input(recipientDocument: _otherCnpj)), isEmpty);
  });

  test('check returns issues in fixed order (R3)', () {
    expect(
      nfe_check.check(
        _input(
          accessKey: '35260747300005000101550010000000011000000014',
          issuerCnpj: '47300005000102',
          recipientDocument: '123',
          invoiceTotalCents: 9999,
        ),
      ),
      [
        'invalid_access_key',
        'invalid_issuer_cnpj',
        'invalid_recipient_document',
        'total_mismatch',
      ],
    );
    expect(nfe_check.check(_input(issuerCnpj: _otherCnpj)), [
      'issuer_key_mismatch',
    ]);
    expect(
      nfe_check.check(
        _input(
          issuerCnpj: '47300005000101',
          productsTotalCents: -100,
          invoiceTotalCents: -100,
        ),
      ),
      ['negative_amount'],
    );
    expect(
      nfe_check.check(
        _input(
          issuerCnpj: '47300005000101',
          productsTotalCents: 100,
          invoiceTotalCents: -1,
        ),
      ),
      ['negative_amount'],
    );
  });

  test('checkItem returns an empty list for valid fields', () {
    expect(
      nfe_check.checkItem(_item(quantity: '2.5', itemTotalCents: 2500)),
      isEmpty,
    );
    expect(
      nfe_check.checkItem(
        _item(
          taxSituation: '101',
          quantity: '3',
          unitPrice: '0.3333',
          itemTotalCents: 100,
        ),
      ),
      isEmpty,
    );
    expect(
      nfe_check.checkItem(
        _item(taxSituation: '102', quantity: '0', itemTotalCents: 0),
      ),
      isEmpty,
    );
    expect(nfe_check.checkItem(_item(itemTotalCents: 2001)), isEmpty);
    expect(nfe_check.checkItem(_item(itemTotalCents: 1999)), isEmpty);
    expect(
      nfe_check.checkItem(
        _item(quantity: ' \u00A02.5\t', itemTotalCents: 2500),
      ),
      isEmpty,
    );
    // HALF_EVEN tie checks: 0.5 -> 0, 1.5 -> 2, 2.5 -> 2, 0.50000001 -> 1.
    expect(
      nfe_check.checkItem(
        _item(quantity: '1', unitPrice: '0.005', itemTotalCents: 0),
      ),
      isEmpty,
    );
    expect(
      nfe_check.checkItem(
        _item(quantity: '1', unitPrice: '0.015', itemTotalCents: 2),
      ),
      isEmpty,
    );
    expect(
      nfe_check.checkItem(
        _item(quantity: '1', unitPrice: '0.025', itemTotalCents: 2),
      ),
      isEmpty,
    );
    expect(
      nfe_check.checkItem(
        _item(quantity: '1', unitPrice: '0.0050000001', itemTotalCents: 1),
      ),
      isEmpty,
    );
  });

  test('checkItem returns issues in fixed order (R4)', () {
    expect(
      nfe_check.checkItem(
        _item(
          ncmCode: '00000000',
          cfopCode: '9999',
          taxSituation: '99',
          itemTotalCents: 2500,
        ),
      ),
      [
        'invalid_ncm',
        'invalid_cfop',
        'invalid_tax_situation',
        'item_total_mismatch',
      ],
    );
    expect(nfe_check.checkItem(_item(itemTotalCents: 2002)), [
      'item_total_mismatch',
    ]);
    expect(nfe_check.checkItem(_item(itemTotalCents: 1998)), [
      'item_total_mismatch',
    ]);
    expect(nfe_check.checkItem(_item(quantity: '-1', itemTotalCents: 1000)), [
      'invalid_amount',
    ]);
    expect(nfe_check.checkItem(_item(unitPrice: '-10.00')), ['invalid_amount']);
    expect(nfe_check.checkItem(_item(itemTotalCents: -1)), ['invalid_amount']);
    expect(
      nfe_check.checkItem(
        _item(quantity: '123456789012', unitPrice: '1', itemTotalCents: 0),
      ),
      ['invalid_amount'],
    );
    expect(
      nfe_check.checkItem(
        _item(quantity: '1.12345', unitPrice: '1', itemTotalCents: 0),
      ),
      ['invalid_amount'],
    );
    expect(
      nfe_check.checkItem(
        _item(quantity: '1', unitPrice: '1.12345678901', itemTotalCents: 0),
      ),
      ['invalid_amount'],
    );
    expect(nfe_check.checkItem(_item(quantity: '1,5', itemTotalCents: 1500)), [
      'invalid_amount',
    ]);
    expect(
      nfe_check.checkItem(
        _item(
          quantity: '99999999999.9999',
          unitPrice: '99999999999.9999999999',
          itemTotalCents: 1 << 40,
        ),
      ),
      ['item_total_mismatch'],
    );
    expect(_input().toString(), contains('NfeCheckInput'));
    expect(_item().toString(), contains('NfeCheckItemInput'));
    expect(
      respond('{"fn":"nfeCheck.check","args":[{"extra":1}]}'),
      contains('error'),
    );
    expect(
      respond('{"fn":"nfeCheck.checkItem","args":[{"extra":1}]}'),
      contains('error'),
    );
  });
}
