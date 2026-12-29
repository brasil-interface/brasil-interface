import 'dart:convert';

import 'package:brasil_interface/pix_charge.dart' as pix_charge;
import 'package:test/test.dart';

/// An immediate charge, with the payer left out unless given.
pix_charge.ImmediateChargeInput _immediate({
  String? payerTaxId,
  String? payerName,
  String? expiration,
  String? message,
}) => pix_charge.ImmediateChargeInput(
  receiver: 'cobranca@example.com',
  amount: '37.00',
  payerTaxId: payerTaxId,
  payerName: payerName,
  expiration: expiration,
  message: message,
);

/// A charge with a due date, with every optional field left out unless given.
pix_charge.DueChargeInput _due({
  String amount = '37.00',
  String? validityDays,
  String? fineType,
  String? fineValue,
  String? interestType,
  String? interestValue,
  String? rebateType,
  String? rebateValue,
  String? discountType,
  String? discountValue,
  String? discountDate,
  String? message,
}) => pix_charge.DueChargeInput(
  receiver: 'cobranca@example.com',
  amount: amount,
  dueDate: '2026-07-31',
  payerTaxId: '11222333000181',
  payerName: 'Empresa de Alimentos SA',
  validityDays: validityDays,
  fineType: fineType,
  fineValue: fineValue,
  interestType: interestType,
  interestValue: interestValue,
  rebateType: rebateType,
  rebateValue: rebateValue,
  discountType: discountType,
  discountValue: discountValue,
  discountDate: discountDate,
  message: message,
);

void main() {
  test('an immediate charge is JSON that reads back', () {
    final body = pix_charge.buildImmediate(
      _immediate(
        payerTaxId: '11222333000181',
        payerName: r'Ana "Naná" \ Souza',
      ),
    );
    expect(jsonDecode(body), {
      'calendario': {'expiracao': 86400},
      'devedor': {'cnpj': '11222333000181', 'nome': r'Ana "Naná" \ Souza'},
      'valor': {'original': '37.00'},
      'chave': 'cobranca@example.com',
    });
  });

  test('a charge with a due date is JSON that reads back', () {
    final body = pix_charge.buildDue(
      _due(
        fineType: '2',
        fineValue: '2',
        interestType: '3',
        interestValue: '1',
        discountType: '1',
        discountValue: '5.5',
        discountDate: '2026-07-20',
      ),
    );
    expect((jsonDecode(body) as Map<String, Object?>)['valor'], {
      'original': '37.00',
      'multa': {'modalidade': 2, 'valorPerc': '2.00'},
      'juros': {'modalidade': 3, 'valorPerc': '1.00'},
      'desconto': {
        'modalidade': 1,
        'descontoDataFixa': [
          {'data': '2026-07-20', 'valorPerc': '5.50'},
        ],
      },
    });
  });

  test('an error names the field and the rule', () {
    expect(
      () => pix_charge.buildDue(_due(discountDate: '2026-07-20')),
      throwsA(
        isA<pix_charge.BrasilInterfaceException>()
            .having((e) => e.kind, 'kind', pix_charge.ErrorKind.invalidArgument)
            .having((e) => e.function, 'function', 'pixCharge.buildDue')
            .having((e) => e.field, 'field', 'discountDate')
            .having((e) => e.rule, 'rule', 'pixCharge.R15'),
      ),
    );
  });

  test('the closed days are not changed', () {
    final closed = ['2026-08-03', '2026-07-31'];
    expect(
      pix_charge.getLastPaymentDate('2026-07-31', 0, closed),
      '2026-08-04',
    );
    expect(closed, ['2026-08-03', '2026-07-31']);
  });
}
