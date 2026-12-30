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
    '{"DetalheMateria":{"Materia":{"IdentificacaoMateria":{'
    ' "CodigoMateria":"160000","DescricaoIdentificacaoMateria":"PL 4507/2023",'
    ' "SiglaSubtipoMateria":"PL","DescricaoSubtipoMateria":"Projeto de Lei",'
    ' "NumeroMateria":"04507","AnoMateria":"2023",'
    ' "IndicadorTramitando":"Sim"}}}}';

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

  test('non-object reply and non-string optional field are upstream', () async {
    final listServer = await serve(body: '[]');
    final err1 = await failure(
      senado.listSenators(baseUrl: listServer.url.toString()),
    );
    expect(err1.kind, ErrorKind.upstream);

    final badEmail = _senatorBody.replaceFirst(
      '"sen.alanrick@senado.leg.br"',
      '123',
    );
    final emailServer = await serve(body: badEmail);
    final err2 = await failure(
      senado.getSenator(5672, baseUrl: emailServer.url.toString()),
    );
    expect(err2.kind, ErrorKind.upstream);
  });
}
