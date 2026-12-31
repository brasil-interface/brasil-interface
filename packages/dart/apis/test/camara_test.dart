// Covers Camara error paths not reached by recorded fixtures.
import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/camara.dart' as camara;
import 'package:test/test.dart';

void main() {
  test('getDeputy rejects null ultimoStatus as upstream', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'dados': {'id': 1, 'ultimoStatus': null},
          }),
        );
      await req.response.close();
    });
    try {
      await expectLater(
        () => camara.getDeputy(1, baseUrl: 'http://127.0.0.1:${server.port}'),
        throwsA(
          isA<camara.BrasilInterfaceApiException>().having(
            (e) => e.kind,
            'kind',
            camara.ErrorKind.upstream,
          ),
        ),
      );
    } finally {
      await server.close();
    }
  });
}
