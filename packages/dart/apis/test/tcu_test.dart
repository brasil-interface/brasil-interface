import 'package:brasil_interface_apis/tcu.dart' as tcu;
import 'package:test/test.dart';

import 'bcb_support.dart';

const _ruling =
    '{"key":"ACORDAO-COMPLETO-0000001","tipo":"ACÓRDÃO","anoAcordao":"2025", '
    '"titulo":"Acórdão 1/2025","numeroAcordao":"1","numeroAta":null, '
    '"colegiado":"Plenário","dataSessao":"2025-02-01", '
    '"relator":"Relator Exemplo","situacao":"OFICIALIZADO","sumario":null, '
    '"urlArquivo":null,"urlArquivoPdf":null,"urlAcordao":null}';

void main() {
  test(
    'rejects non-DD/MM/YYYY dates and non-array bodies as upstream',
    () async {
      final badDate = await serve(body: '[$_ruling]');
      await expectLater(
        tcu.listRulings(0, 1, baseUrl: badDate.url.toString()),
        throwsA(
          isA<tcu.BrasilInterfaceApiException>().having(
            (e) => e.kind,
            'kind',
            tcu.ErrorKind.upstream,
          ),
        ),
      );

      final badBody = await serve(body: '{}');
      await expectLater(
        tcu.listDebarredCompanies(baseUrl: badBody.url.toString()),
        throwsA(
          isA<tcu.BrasilInterfaceApiException>().having(
            (e) => e.kind,
            'kind',
            tcu.ErrorKind.upstream,
          ),
        ),
      );
    },
  );

  test('skips non-CNPJ rows missing other fields', () async {
    final server = await serve(body: '[{"tipoRegistro":"CPF"}]');
    final rows = await tcu.listDebarredCompanies(
      baseUrl: server.url.toString(),
    );
    expect(rows, isEmpty);
  });
}
