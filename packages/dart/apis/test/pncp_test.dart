import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/pncp.dart' as pncp;
import 'package:brasil_interface_apis/src/generated/registry.dart' as reg;
import 'package:test/test.dart';

const Map<String, Object?> _sampleTender = {
  'numeroControlePNCP': '11222333000181-1-000001/2026',
  'numeroCompra': 'PE-001',
  'anoCompra': 2026,
  'processo': 'PROC-001/2026',
  'situacaoCompraNome': 'Divulgada no PNCP',
  'orgaoEntidade': {'cnpj': '11222333000181', 'razaoSocial': 'ORG'},
  'unidadeOrgao': {
    'municipioNome': 'Vila',
    'nomeUnidade': 'SEC',
    'ufSigla': 'SP',
  },
  'modalidadeId': 6,
  'modalidadeNome': 'Pregao',
  'objetoCompra': 'Material.',
  'valorTotalEstimado': 125.5,
  'dataPublicacaoPncp': '2026-12-01T09:00:00',
};

Future<String> _serve(int status, String body) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    req.response.statusCode = status;
    if (status != 204) req.response.write(body);
    await req.response.close();
  });
  addTearDown(server.close);
  return 'http://127.0.0.1:${server.port}';
}

void main() {
  test('listTenders validates query before requesting', () async {
    final badQueries = [
      const pncp.TenderQuery(
        startDate: 'bad',
        endDate: '2026-12-02',
        modality: 6,
      ),
      const pncp.TenderQuery(
        startDate: '2026-12-05',
        endDate: '2026-12-01',
        modality: 6,
      ),
      const pncp.TenderQuery(
        startDate: '2026-12-01',
        endDate: '2026-12-02',
        modality: 0,
      ),
      const pncp.TenderQuery(
        startDate: '2026-12-01',
        endDate: '2026-12-02',
        modality: 6,
        page: 0,
      ),
    ];
    for (final q in badQueries) {
      await expectLater(
        pncp.listTenders(q),
        throwsA(isA<pncp.BrasilInterfaceApiException>()),
      );
    }
  });

  test('listTenders rejects malformed upstream payloads', () async {
    const q = pncp.TenderQuery(
      startDate: '2026-12-01',
      endDate: '2026-12-02',
      modality: 6,
    );
    final badBodies = [
      'not-json',
      jsonEncode({'data': <Object?>[]}),
      jsonEncode({
        'data': [
          {..._sampleTender, 'anoCompra': 'x'},
        ],
        'paginasRestantes': 0,
      }),
      jsonEncode({
        'data': [
          {..._sampleTender, 'anoCompra': 1.5},
        ],
        'paginasRestantes': 0,
      }),
      jsonEncode({
        'data': [
          {..._sampleTender, 'anoCompra': 'x'},
        ],
        'paginasRestantes': 0,
      }).replaceFirst('"x"', '9007199254740993'),
    ];
    for (final body in badBodies) {
      final url = await _serve(200, body);
      await expectLater(
        pncp.listTenders(q, baseUrl: url),
        throwsA(isA<pncp.BrasilInterfaceApiException>()),
      );
    }
  });

  test('getOrgan validates CNPJ before requesting', () async {
    await expectLater(
      pncp.getOrgan('1' * 257),
      throwsA(isA<pncp.BrasilInterfaceApiException>()),
    );
    await expectLater(
      pncp.getOrgan('123'),
      throwsA(isA<pncp.BrasilInterfaceApiException>()),
    );
  });

  test('registry helpers reject non-object and bad fields', () {
    expect(
      () => reg.readRecord('bad', 'pncp.listTenders', 'query', 'pncp.R2'),
      throwsA(isA<pncp.BrasilInterfaceApiException>()),
    );
    expect(
      () => reg.readField<String>(
        const {'startDate': 123},
        'startDate',
        'pncp.listTenders',
        'pncp.R2',
      ),
      throwsA(isA<pncp.BrasilInterfaceApiException>()),
    );
  });
}
