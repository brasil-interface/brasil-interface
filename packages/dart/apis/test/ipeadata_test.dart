import 'dart:async';
import 'dart:io';

import 'package:brasil_interface_apis/ipeadata.dart' as ipeadata;
import 'package:test/test.dart';

Future<void> _expectUpstream(
  String body,
  Future<Object?> Function(String baseUrl) call,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(server.close);
  server.listen((req) {
    req.response.headers.contentType = ContentType.json;
    req.response.write(body);
    unawaited(req.response.close());
  });
  final base = 'http://127.0.0.1:${server.port}';
  await expectLater(
    () => call(base),
    throwsA(
      isA<ipeadata.BrasilInterfaceApiException>().having(
        (e) => e.kind,
        'kind',
        ipeadata.ErrorKind.upstream,
      ),
    ),
  );
}

void main() {
  test('zeros inside a number take no time', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final number = '1.${'0' * 60000}1';
    server.listen((req) {
      req.response
        ..headers.contentType = ContentType.json
        ..write(
          '{"value":[{"SERCODIGO":"S","VALDATA":"1980-01-01",'
          '"VALVALOR":${number}00,"NIVNOME":"","TERCODIGO":""}]}',
        );
      unawaited(req.response.close());
    });
    final watch = Stopwatch()..start();
    final rows = await ipeadata.getValues(
      'S',
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    expect(rows.single.value, number);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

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

  test('rejects invalid numeric, date, and boolean shapes', () async {
    await _expectUpstream(
      '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01",'
      '"VALVALOR":1e-9223372036854775808,"NIVNOME":"","TERCODIGO":""}]}',
      (base) => ipeadata.getValues('S', baseUrl: base),
    );
    await _expectUpstream(
      '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01",'
      '"VALVALOR":"1","NIVNOME":"","TERCODIGO":""}]}',
      (base) => ipeadata.getValues('S', baseUrl: base),
    );
    await _expectUpstream(
      '{"value":[{"SERCODIGO":"S","VALDATA":"bad",'
      '"VALVALOR":1,"NIVNOME":"","TERCODIGO":""}]}',
      (base) => ipeadata.getValues('S', baseUrl: base),
    );
    await _expectUpstream(
      '{"value":[{"SERCODIGO":"S","SERNOME":null,"SERCOMENTARIO":null,'
      '"SERATUALIZACAO":null,"BASNOME":null,"FNTSIGLA":null,"FNTNOME":null,'
      '"FNTURL":null,"PERNOME":null,"UNINOME":null,"MULNOME":null,'
      '"SERSTATUS":null,"TEMCODIGO":1,"PAICODIGO":null,"SERNUMERICA":"yes"}]}',
      (base) => ipeadata.getMetadata('S', baseUrl: base),
    );
  });
}
