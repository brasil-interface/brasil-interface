import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/ibge_sidra.dart' as sidra;
import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/generated/registry.dart';
import 'package:test/test.dart';

const String _header =
    '{"NC":"Nível Territorial (Código)","NN":"Nível Territorial","V":"Valor", '
    '"D1C":"Brasil (Código)","D1N":"Brasil","D2C":"Variável (Código)", '
    '"D2N":"Variável","D3C":"Ano (Código)","D3N":"Ano"}';
const String _dims =
    '"D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023"';

const sidra.SidraQuery _valid = sidra.SidraQuery(
  table: '1612',
  territoryLevel: '1',
  territory: 'all',
  variable: '214',
  period: '2023',
);

Future<HttpServer> _serve(int status, String body) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  unawaited(
    server.forEach((req) async {
      req.response.statusCode = status;
      req.response.write(body);
      await req.response.close();
    }),
  );
  return server;
}

void main() {
  test('validates query fields and classifications', () async {
    final tooMany = [
      for (var i = 1; i <= 11; i++)
        sidra.SidraClassificationFilter(id: '$i', categories: 'all'),
    ];
    final badQueries = [
      const sidra.SidraQuery(
        table: '\uD800',
        territoryLevel: '1',
        territory: 'all',
        variable: '214',
        period: '2023',
      ),
      sidra.SidraQuery(
        table: '1' * 257,
        territoryLevel: '1',
        territory: 'all',
        variable: '214',
        period: '2023',
      ),
      const sidra.SidraQuery(
        table: '  ',
        territoryLevel: '1',
        territory: 'all',
        variable: '214',
        period: '2023',
      ),
      const sidra.SidraQuery(
        table: 'abc',
        territoryLevel: '1',
        territory: 'all',
        variable: '214',
        period: '2023',
      ),
      sidra.SidraQuery(
        table: '1612',
        territoryLevel: '1',
        territory: 'all',
        variable: '214',
        period: '2023',
        classifications: tooMany,
      ),
      const sidra.SidraQuery(
        table: '1612',
        territoryLevel: '1',
        territory: 'all',
        variable: '214',
        period: '2023',
        classifications: [
          sidra.SidraClassificationFilter(id: 'x', categories: 'all'),
        ],
      ),
    ];
    for (final q in badQueries) {
      await expectLater(
        sidra.query(q),
        throwsA(
          isA<BrasilInterfaceApiException>().having(
            (e) => e.kind,
            'kind',
            ErrorKind.invalidArgument,
          ),
        ),
      );
    }

    const opts = Options('ibgeSidra.query', {});
    expect(
      () => registry['ibgeSidra.query']!(['bad'], opts),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.kind,
          'kind',
          ErrorKind.invalidArgument,
        ),
      ),
    );
    expect(
      () => registry['ibgeSidra.query']!([
        {
          'table': '1612',
          'territoryLevel': '1',
          'territory': 'all',
          'variable': '214',
          'period': '2023',
          'classifications': ['bad'],
        },
      ], opts),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.kind,
          'kind',
          ErrorKind.invalidArgument,
        ),
      ),
    );
    expect(
      () => registry['ibgeSidra.query']!([
        {
          'table': 123,
          'territoryLevel': '1',
          'territory': 'all',
          'variable': '214',
          'period': '2023',
        },
      ], opts),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.kind,
          'kind',
          ErrorKind.invalidArgument,
        ),
      ),
    );
  });

  test('handles bad upstream shapes, multi classifications, and 404', () async {
    final badBodies = [
      '{}',
      '[]',
      '[{"NC":"bad","V":"Valor"}]',
      '[{"NC":"Nível Territorial (Código)","V":"Valor","D4N":123}]',
      '[$_header,1]',
      '[$_header,{"NC":"1","NN":"B","V":"a",$_dims}]',
      '[$_header,{"NC":"1","NN":"B","V":"AB",$_dims}]',
      '[$_header,{"NC":1,"NN":"B","V":"1",$_dims}]',
      '[$_header,{"NC":"1","NN":"B","MC":1,"V":"1",$_dims}]',
    ];
    for (final body in badBodies) {
      final server = await _serve(200, body);
      try {
        await expectLater(
          sidra.query(_valid, baseUrl: 'http://127.0.0.1:${server.port}'),
          throwsA(
            isA<BrasilInterfaceApiException>().having(
              (e) => e.kind,
              'kind',
              ErrorKind.upstream,
            ),
          ),
        );
      } finally {
        await server.close(force: true);
      }
    }

    final multi = jsonEncode([
      {
        'NC': 'Nível Territorial (Código)',
        'V': 'Valor',
        'D10N': 'Dez',
        'D4N': 'Sexo',
        'D2N': 'Var',
      },
      {
        'NC': '1',
        'NN': 'B',
        'MC': null,
        'MN': '',
        'V': '10.00',
        'D1C': '1',
        'D1N': 'B',
        'D2C': '2',
        'D2N': 'V',
        'D3C': '2023',
        'D3N': '2023',
        'D4C': '4',
        'D4N': 'Homens',
        'D10C': '1',
        'D10N': 'Um',
      },
    ]);
    final okServer = await _serve(200, multi);
    try {
      final rows = await sidra.query(
        _valid,
        baseUrl: 'http://127.0.0.1:${okServer.port}',
      );
      expect(rows.single.unitCode, isNull);
      expect(rows.single.unitName, isNull);
      expect(
        rows.single.classifications.map((c) => c.classification).toList(),
        ['Sexo', 'Dez'],
      );
    } finally {
      await okServer.close(force: true);
    }

    final s404 = await _serve(404, 'missing');
    try {
      await expectLater(
        sidra.query(_valid, baseUrl: 'http://127.0.0.1:${s404.port}'),
        throwsA(
          isA<BrasilInterfaceApiException>().having(
            (e) => e.kind,
            'kind',
            ErrorKind.notFound,
          ),
        ),
      );
    } finally {
      await s404.close(force: true);
    }
  });
}
