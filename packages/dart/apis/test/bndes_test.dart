import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/bndes.dart' as bndes;
import 'package:brasil_interface_apis/src/generated/registry.dart';
import 'package:test/test.dart';

void main() {
  test('search, get, 404, and validation errors', () async {
    var status = 200;
    var body = '{}';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((req) {
      req.response
        ..statusCode = status
        ..write(body);
      unawaited(req.response.close());
    });
    final baseUrl = 'http://127.0.0.1:${server.port}';

    body = jsonEncode({
      'success': true,
      'result': {
        'count': 21,
        'results': [
          {
            'id': '1',
            'name': 'n',
            'title': 't',
            'notes': null,
            'url': '',
            'organization': null,
            'metadata_modified': null,
            'num_resources': 0,
          },
        ],
      },
    });
    final page = await bndes.searchDatasets(
      const bndes.BndesDatasetSearchQuery(query: 'a b'),
      baseUrl: baseUrl,
    );
    expect(page.hasMore, isTrue);
    expect(page.items.first.link, isNull);

    status = 404;
    body = '{}';
    await expectLater(
      bndes.searchDatasets(
        const bndes.BndesDatasetSearchQuery(query: 'a'),
        baseUrl: baseUrl,
      ),
      throwsA(isA<bndes.BrasilInterfaceApiException>()),
    );
    expect(await bndes.getDataset('missing', baseUrl: baseUrl), isNull);

    await expectLater(
      bndes.searchDatasets(
        const bndes.BndesDatasetSearchQuery(query: 'bad\uD800'),
        baseUrl: baseUrl,
      ),
      throwsA(isA<bndes.BrasilInterfaceApiException>()),
    );
    await expectLater(
      bndes.getDataset('bad\uD800', baseUrl: baseUrl),
      throwsA(isA<bndes.BrasilInterfaceApiException>()),
    );

    final search = registry['bndes.searchDatasets']!;
    const opts = Options('bndes.searchDatasets', {});
    expect(
      () => search(['nope'], opts),
      throwsA(isA<bndes.BrasilInterfaceApiException>()),
    );
    expect(
      () => search([
        {'query': 123},
      ], opts),
      throwsA(isA<bndes.BrasilInterfaceApiException>()),
    );
    expect(
      () => search([
        {'query': 'ok', 'page': 'x'},
      ], opts),
      throwsA(isA<bndes.BrasilInterfaceApiException>()),
    );
  });
}
