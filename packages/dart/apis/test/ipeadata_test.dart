import 'dart:async';
import 'dart:io';

import 'package:brasil_interface_apis/ipeadata.dart' as ipeadata;
import 'package:test/test.dart';

void main() {
  test('encodes quotes and expands scientific notation', () async {
    final seen = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((req) {
      seen.add(req.uri.toString());
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path.contains('Metadados')) {
        req.response.write('{"value":[]}');
      } else {
        req.response.write(
          '{"value":['
          '{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00",'
          '"VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},'
          '{"SERCODIGO":"S","VALDATA":"1980-01-01",'
          '"VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},'
          '{"SERCODIGO":"S","VALDATA":"1980-02-01",'
          '"VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},'
          '{"SERCODIGO":"S","VALDATA":"1980-03-01",'
          '"VALVALOR":null,"NIVNOME":"","TERCODIGO":""}'
          ']}',
        );
      }
      unawaited(req.response.close());
    });
    final base = 'http://127.0.0.1:${server.port}';
    expect(await ipeadata.getMetadata("A'B*C", baseUrl: base), isNull);
    final rows = await ipeadata.getValues('S', baseUrl: base);
    expect(
      rows.map((r) => r.value).toList(),
      equals(['0.0000000076183', '12300', '0', null]),
    );
    expect(seen.first, equals("/api/odata4/Metadados('A%27%27B%2AC')"));
  });

  test('reports ipeadata.R1 for lone surrogate', () async {
    await expectLater(
      () => ipeadata.getMetadata('\uD800'),
      throwsA(
        isA<ipeadata.BrasilInterfaceApiException>()
            .having((e) => e.kind, 'kind', ipeadata.ErrorKind.invalidInput)
            .having((e) => e.rule, 'rule', 'ipeadata.R1'),
      ),
    );
  });

  test('rejects signed minimum exponent as upstream', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((req) {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01",'
        '"VALVALOR":1e-9223372036854775808,"NIVNOME":"","TERCODIGO":""}]}',
      );
      unawaited(req.response.close());
    });
    final base = 'http://127.0.0.1:${server.port}';
    await expectLater(
      () => ipeadata.getValues('S', baseUrl: base),
      throwsA(
        isA<ipeadata.BrasilInterfaceApiException>().having(
          (e) => e.kind,
          'kind',
          ipeadata.ErrorKind.upstream,
        ),
      ),
    );
  });
}
