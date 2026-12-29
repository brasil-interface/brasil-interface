import 'dart:convert';

import 'package:brasil_interface/pix_charge.dart' as pix_charge;
import 'package:brasil_interface/pix_payment.dart' as pix_payment;
import 'package:test/test.dart';

final Map<String, Object?> _pix = {
  'endToEndId': 'E12345678202009091221abcdef12345',
  'valor': '110.00',
  'horario': '2020-09-09T20:15:00.358Z',
};

void main() {
  test('a refund is JSON that reads back', () {
    const description = r'Troco "devolvido" \ fim';
    final body = pix_payment.buildRefund(
      const pix_payment.RefundInput(amount: '7.9', description: description),
    );
    expect(jsonDecode(body), {'valor': '7.90', 'descricao': description});
  });

  test('half of a surrogate pair is not text', () {
    Matcher refuses(String rule) => throwsA(
      isA<pix_payment.BrasilInterfaceException>()
          .having((e) => e.kind, 'kind', pix_payment.ErrorKind.invalidArgument)
          .having((e) => e.rule, 'rule', rule),
    );
    final half = String.fromCharCode(0xD800);
    expect(
      () => pix_payment.buildRefund(
        pix_payment.RefundInput(amount: '1.00', description: 'a$half'),
      ),
      refuses('pixPayment.R1'),
    );
    expect(
      () => pix_charge.buildImmediate(
        pix_charge.ImmediateChargeInput(
          receiver: 'cobranca@example.com',
          amount: '1.00',
          message: half,
        ),
      ),
      refuses('pixCharge.R3'),
    );
  });

  test('a payment and its refunds come from the same body', () {
    final refund = {
      'id': '1',
      'rtrId': 'D12345678202009091221abcdf098765',
      'valor': '10.00',
      'horario': {'solicitacao': _pix['horario']},
      'status': 'EM_PROCESSAMENTO',
    };
    final body = jsonEncode({
      'pix': [
        _pix,
        {
          ..._pix,
          'devolucoes': [refund],
        },
      ],
    });
    expect(pix_payment.getPayments(body), hasLength(2));
    final refunds = pix_payment.getRefunds(body);
    expect(refunds, hasLength(1));
    expect(refunds.single.endToEndId, _pix['endToEndId']);
    expect(refunds.single.refundId, '1');
    expect(refunds.single.nature, 'ORIGINAL');
    expect(refunds.single.settledAt, isNull);
  });

  test('the body of a charge that was built is not a notification', () {
    final body = pix_charge.buildImmediate(
      const pix_charge.ImmediateChargeInput(
        receiver: 'cobranca@example.com',
        amount: '1.00',
      ),
    );
    expect(
      () => pix_payment.getPayments(body),
      throwsA(
        isA<pix_payment.BrasilInterfaceException>()
            .having((e) => e.kind, 'kind', pix_payment.ErrorKind.invalidInput)
            .having((e) => e.rule, 'rule', 'pixPayment.R6'),
      ),
    );
  });

  test('a body has up to 1,000,000 characters, counted as code points', () {
    const start = '{"pix":[],"x":"';
    final body = '$start${'😀' * (1000000 - start.length - 2)}"}';
    expect(pix_payment.getPayments(body), isEmpty);
    expect(
      () => pix_payment.getPayments('$body '),
      throwsA(
        isA<pix_payment.BrasilInterfaceException>()
            .having((e) => e.kind, 'kind', pix_payment.ErrorKind.invalidInput)
            .having((e) => e.rule, 'rule', 'pixPayment.R5'),
      ),
    );
  });

  test('a body nested too deep is invalid_input, not a crash', () {
    expect(
      () => pix_payment.getCharges('[' * 1000000),
      throwsA(
        isA<pix_payment.BrasilInterfaceException>()
            .having((e) => e.kind, 'kind', pix_payment.ErrorKind.invalidInput)
            .having((e) => e.rule, 'rule', 'pixPayment.R5'),
      ),
    );
  });
}
