// The Senado calls against a local socket: string formatting and invalid
// reply shapes.
import 'package:brasil_interface_apis/senado.dart' as senado;
import 'package:brasil_interface_apis/src/errors.dart';
import 'package:test/test.dart';

import 'bcb_support.dart';

const _senatorBody =
    '{"DetalheParlamentar":{"Parlamentar":{"IdentificacaoParlamentar":{'
    ' "CodigoParlamentar":"5672","NomeParlamentar":"Alan Rick",'
    ' "NomeCompletoParlamentar":"Alan Rick Miranda",'
    ' "SexoParlamentar":"Masculino","UfParlamentar":"AC",'
    ' "EmailParlamentar":"sen.alanrick@senado.leg.br"}}}}';

const _matterBody =
    '[{"id":8542078,"codigoMateria":160000,"identificacao":"PL 4507/2023",'
    ' "tramitando":"Sim"}]';

void main() {
  test('toString includes key fields', () async {
    final sServer = await serve(body: _senatorBody);
    final senator = await senado.getSenator(
      5672,
      baseUrl: sServer.url.toString(),
    );
    expect(senator.toString(), contains('code: 5672'));

    final mServer = await serve(body: _matterBody);
    final matter = await senado.getMatter(
      160000,
      baseUrl: mServer.url.toString(),
    );
    expect(matter.toString(), contains('identification: PL 4507/2023'));
  });

  test('malformed replies and bad field types are upstream', () async {
    for (final body in ['[]']) {
      final listServer = await serve(body: body);
      final err = await failure(
        senado.listSenators(baseUrl: listServer.url.toString()),
      );
      expect(err.kind, ErrorKind.upstream);
    }

    final badEmail = _senatorBody.replaceFirst(
      '"sen.alanrick@senado.leg.br"',
      '123',
    );
    final emailServer = await serve(body: badEmail);
    final emailErr = await failure(
      senado.getSenator(5672, baseUrl: emailServer.url.toString()),
    );
    expect(emailErr.kind, ErrorKind.upstream);

    const badMatter =
        '[{"id":0,"codigoMateria":160000,'
        ' "identificacao":"PL 1","tramitando":"Sim"}]';
    for (final body in ['{}', badMatter]) {
      final mServer = await serve(body: body);
      final mErr = await failure(
        senado.getMatter(160000, baseUrl: mServer.url.toString()),
      );
      expect(mErr.kind, ErrorKind.upstream);
    }
  });
}
