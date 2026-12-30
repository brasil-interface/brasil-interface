import 'package:brasil_interface/nfe_rejection.dart' as nfe_rejection;
import 'package:test/test.dart';

void main() {
  test(
    'accepts three or four digits with spaces at any place and at the ends',
    () {
      expect(nfe_rejection.isValid('100'), isTrue);
      expect(nfe_rejection.isValid('204'), isTrue);
      expect(nfe_rejection.isValid('301'), isTrue);
      expect(nfe_rejection.isValid('1000'), isTrue);
      expect(nfe_rejection.isValid('1368'), isTrue);
      expect(nfe_rejection.isValid(' 204 '), isTrue);
      expect(nfe_rejection.isValid('2 04'), isTrue);
      expect(nfe_rejection.isValid(' 10 00 '), isTrue);
    },
  );

  test(
    'rejects a code not in the table, a wrong length and non-ASCII digits',
    () {
      expect(nfe_rejection.isValid('000'), isFalse);
      expect(nfe_rejection.isValid('20'), isFalse);
      expect(nfe_rejection.isValid('2040'), isFalse);
      expect(nfe_rejection.isValid('20400'), isFalse);
      expect(nfe_rejection.isValid('20A'), isFalse);
      expect(nfe_rejection.isValid(''), isFalse);
      expect(nfe_rejection.isValid('２０４'), isFalse);
    },
  );

  test('returns the record of a code, and null for an unknown one', () {
    final processing = nfe_rejection.get('100');
    expect(processing?.code, '100');
    expect(processing?.category, 'processing');
    expect(processing?.message, 'Autorizado o uso da NF-e');
    expect(processing?.fix, isNull);

    final rejected = nfe_rejection.get(' 204 ');
    expect(rejected?.code, '204');
    expect(rejected?.category, 'rejected');
    expect(
      rejected?.message,
      'Rejeição: Duplicidade de NF-e [nRec:999999999999999]',
    );
    expect(
      rejected?.fix,
      'Consulte a chave de acesso na SEFAZ; esta numeração e série já foi '
      'autorizada anteriormente.',
    );

    final denied = nfe_rejection.get('301');
    expect(denied?.code, '301');
    expect(denied?.category, 'denied');
    expect(denied?.message, 'Uso Denegado: Irregularidade fiscal do emitente');
    expect(
      denied?.fix,
      'Regularize a situação cadastral do emitente junto à SEFAZ da UF antes '
      'de emitir novas notas.',
    );

    final nt1000 = nfe_rejection.get('1000');
    expect(nt1000?.code, '1000');
    expect(nt1000?.category, 'rejected');
    expect(
      nt1000?.message,
      'Município do fato gerador do IBS informado indevidamente',
    );
    expect(nt1000?.fix, isNull);

    final nt1368 = nfe_rejection.get('1368');
    expect(nt1368?.code, '1368');
    expect(nt1368?.category, 'rejected');
    expect(
      nt1368?.message,
      'Código de Crédito Presumido (cCredPres) da Operação não permitido '
      '[nItem: 999]',
    );
    expect(nt1368?.fix, isNull);

    expect(nfe_rejection.get('000'), isNull);
    expect(nfe_rejection.get(''), isNull);
  });
}
