import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/aneel.dart' as aneel;
import 'package:brasil_interface_apis/src/generated/registry.dart';
import 'package:test/test.dart';

void main() {
  test('validates page and query before network', () async {
    await expectLater(
      aneel.listTariffFlags(0),
      throwsA(
        isA<aneel.BrasilInterfaceApiException>()
            .having((e) => e.kind, 'kind', aneel.ErrorKind.invalidArgument)
            .having((e) => e.field, 'field', 'page'),
      ),
    );
    await expectLater(
      aneel.searchDatasets(const aneel.AneelDatasetSearchQuery(query: '   ')),
      throwsA(
        isA<aneel.BrasilInterfaceApiException>()
            .having((e) => e.kind, 'kind', aneel.ErrorKind.invalidArgument)
            .having((e) => e.field, 'field', 'query'),
      ),
    );
    await expectLater(
      aneel.searchDatasets(
        const aneel.AneelDatasetSearchQuery(query: 'energia', page: 0),
      ),
      throwsA(
        isA<aneel.BrasilInterfaceApiException>()
            .having((e) => e.kind, 'kind', aneel.ErrorKind.invalidArgument)
            .having((e) => e.field, 'field', 'page'),
      ),
    );
  });

  test('registry attributes bad query record and field to aneel.R4', () async {
    final entry = registry['aneel.searchDatasets']!;
    const options = Options('aneel.searchDatasets', {});
    await expectLater(
      () => entry(['bad'], options),
      throwsA(
        isA<aneel.BrasilInterfaceApiException>()
            .having((e) => e.kind, 'kind', aneel.ErrorKind.invalidArgument)
            .having((e) => e.field, 'field', 'query')
            .having((e) => e.rule, 'rule', 'aneel.R4'),
      ),
    );
    await expectLater(
      () => entry([
        {'query': 1},
      ], options),
      throwsA(
        isA<aneel.BrasilInterfaceApiException>()
            .having((e) => e.kind, 'kind', aneel.ErrorKind.invalidArgument)
            .having((e) => e.field, 'field', 'query')
            .having((e) => e.rule, 'rule', 'aneel.R4'),
      ),
    );
  });

  test('formats TariffFlag and rejects non-object organization', () async {
    const flag = aneel.TariffFlag(
      id: 1,
      generatedDate: '2026-12-01',
      competenceDate: '2026-12-01',
      flagName: 'Verde',
      additionalValue: ',00',
    );
    expect(flag.toString(), contains('Verde'));

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((req) async {
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'success': true,
            'result': {
              'count': 1,
              'results': [
                {
                  'id': 'ds-1',
                  'name': 'demo',
                  'title': 'Demo',
                  'notes': null,
                  'organization': 'bad',
                  'num_resources': 0,
                  'metadata_modified': null,
                  'license_title': null,
                },
              ],
            },
          }),
        );
      await req.response.close();
    });
    await expectLater(
      aneel.searchDatasets(
        const aneel.AneelDatasetSearchQuery(query: 'energia'),
        baseUrl: 'http://127.0.0.1:${server.port}',
      ),
      throwsA(
        isA<aneel.BrasilInterfaceApiException>().having(
          (e) => e.kind,
          'kind',
          aneel.ErrorKind.upstream,
        ),
      ),
    );
  });
}
