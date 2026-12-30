import 'package:brasil_interface_apis/siconfi.dart' as siconfi;
import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/generated/registry.dart';
import 'package:brasil_interface_apis/src/generated/registry/siconfi.dart'
    as reg;
import 'package:test/test.dart';

import 'bcb_support.dart';

void main() {
  test('validation, annex and pagination edge cases', () async {
    await expectLater(
      siconfi.getRreo(2024, 1, 35, annex: 'a' * 257),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R7',
        ),
      ),
    );
    await expectLater(
      siconfi.getRreo(2024, 1, 35, annex: 'a\uD800'),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R7',
        ),
      ),
    );
    final nonObj = await serve(body: '[]');
    await expectLater(
      siconfi.listEntities(baseUrl: nonObj.url.toString()),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R2',
        ),
      ),
    );
    final emptyMore = await serve(body: '{"items":[],"hasMore":true}');
    await expectLater(
      siconfi.listEntities(baseUrl: emptyMore.url.toString()),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R2',
        ),
      ),
    );
    final loop = await serve(body: '{"items":[{}],"hasMore":true}');
    await expectLater(
      siconfi.listEntities(baseUrl: loop.url.toString()),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R2',
        ),
      ),
    );
    final okRgf = await serve(
      body:
          '{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"S", '
          '"instituicao":"C","cod_ibge":4305371,"uf":"RS","co_poder":"E", '
          '"populacao":1,"anexo":"RGF-Anexo 01","esfera":"M","rotulo":"L", '
          '"coluna":"C","cod_conta":"A","conta":"D","valor":-1.5}], '
          '"hasMore":false}',
    );
    final rgf = await siconfi.getRgf(
      2024,
      1,
      4305371,
      'e',
      periodicity: siconfi.Periodicity.semestral,
      statementType: siconfi.StatementType.simplified,
      annex: 'RGF-Anexo 01',
      baseUrl: okRgf.url.toString(),
    );
    expect(rgf, hasLength(1));

    final okDca = await serve(
      body:
          '{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35, '
          '"uf":"SP","anexo":"DCA-Anexo I-AB","rotulo":"L","coluna":"C", '
          '"cod_conta":"A","conta":"D","valor":0,"populacao":1}], '
          '"hasMore":false}',
    );
    final dca = await siconfi.getDca(
      2023,
      35,
      annex: 'DCA-Anexo I-AB!',
      baseUrl: okDca.url.toString(),
    );
    expect(dca, hasLength(1));
    expect(okDca.targets.first, contains('no_anexo=DCA-Anexo%20I-AB%21'));

    // Registry rejects invalid enum names.
    await expectLater(
      reg.siconfiEntries['siconfi.getRreo']!([
        2024,
        1,
        35,
      ], const Options('siconfi.getRreo', {'statementType': 'bad'})),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R4',
        ),
      ),
    );
    await expectLater(
      reg.siconfiEntries['siconfi.getRgf']!([
        2024,
        1,
        35,
        'E',
      ], const Options('siconfi.getRgf', {'periodicity': 'bad'})),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R5',
        ),
      ),
    );
    await expectLater(
      reg.siconfiEntries['siconfi.getRgf']!([
        2024,
        1,
        35,
        'E',
      ], const Options('siconfi.getRgf', {'statementType': 'bad'})),
      throwsA(
        isA<BrasilInterfaceApiException>().having(
          (e) => e.rule,
          'rule',
          'siconfi.R5',
        ),
      ),
    );
  });
}
