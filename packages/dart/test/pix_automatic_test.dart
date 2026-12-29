import 'dart:convert';

import 'package:brasil_interface/pix_automatic.dart' as pix_automatic;
import 'package:test/test.dart';

const String _id = 'RR1234567820240115abcdefghijk';

void main() {
  test('a recurrence is JSON that reads back', () {
    final body = pix_automatic.buildRecurrence(
      const pix_automatic.RecurrenceInput(
        contract: '63100862',
        payerTaxId: '123.456.789-09',
        payerName: 'Fulano de Tal',
        startDate: '2024-04-01',
        frequency: 'MENSAL',
        retryPolicy: 'NAO_PERMITE',
        minimumAmount: '50',
      ),
    );
    expect(jsonDecode(body), {
      'vinculo': {
        'contrato': '63100862',
        'devedor': {'cpf': '12345678909', 'nome': 'Fulano de Tal'},
      },
      'calendario': {'dataInicial': '2024-04-01', 'periodicidade': 'MENSAL'},
      'valor': {'valorMinimoRecebedor': '50.00'},
      'politicaRetentativa': 'NAO_PERMITE',
    });
  });

  test('the id of a recurrence is trimmed in a charge', () {
    final body = pix_automatic.buildCharge(
      const pix_automatic.RecurringChargeInput(
        recurrenceId: ' RR1234567820240115abcdefghijk ',
        amount: '106.07',
        dueDate: '2024-04-15',
        account: '012682',
        accountType: 'CORRENTE',
      ),
    );
    expect(jsonDecode(body), containsPair('idRec', _id));
    expect(jsonDecode(body), containsPair('ajusteDiaUtil', true));
    expect(pix_automatic.getRecurrenceInfo(' $_id ').createdOn, '2024-01-15');
  });

  test('a rejection says why', () {
    final body = jsonEncode({
      'recs': [
        {
          'idRec': _id,
          'status': 'REJEITADA',
          'encerramento': {
            'rejeicao': {
              'codigo': 'AP13',
              'descricao': 'Rejeitada pelo pagador',
            },
          },
        },
      ],
    });
    final notice = pix_automatic.getRecurrences(body).single;
    expect(
      [notice.recurrenceId, notice.status, notice.reasonCode, notice.reason],
      [_id, 'REJEITADA', 'AP13', 'Rejeitada pelo pagador'],
    );
  });
}
