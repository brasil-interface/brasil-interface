import 'package:brasil_interface/nfse_dps.dart' as nfse_dps;
import 'package:brasil_interface/src/respond.dart';
import 'package:test/test.dart';

const _cnpjId = 'DPS355030824730000500010100001000000000000001';
const _alnumId = 'DPS3550308212ABC34501DE3500001000000000000001';
const _cpfId = 'DPS355030810001234567890900001000000000000001';

Matcher _error(nfse_dps.ErrorKind kind, String fn, String rule) => throwsA(
  isA<nfse_dps.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.function, 'function', fn)
      .having((e) => e.rule, 'rule', rule),
);

void main() {
  test('isValidId accepts CNPJ, alphanumeric CNPJ, CPF, spaced and lowercase '
      'identifiers', () {
    expect(nfse_dps.isValidId(_cnpjId), isTrue);
    expect(nfse_dps.isValidId(_alnumId), isTrue);
    expect(nfse_dps.isValidId(_cpfId), isTrue);
    expect(nfse_dps.isValidId(' ${_alnumId.toLowerCase()} '), isTrue);
    expect(
      nfse_dps.isValidId('DPS 3550308 247300005000101 00001 000000000000001'),
      isTrue,
    );
  });

  test('isValidId rejects bad prefix, padding, type, length, and over 256 '
      'code points', () {
    expect(nfse_dps.isValidId(''), isFalse);
    expect(
      nfse_dps.isValidId('DPS355030811111234567890900001000000000000001'),
      isFalse,
    );
    expect(
      nfse_dps.isValidId('NFS355030824730000500010100001000000000000001'),
      isFalse,
    );
    expect(
      nfse_dps.isValidId('DPS355030834730000500010100001000000000000001'),
      isFalse,
    );
    expect(nfse_dps.isValidId(_cnpjId.substring(0, 44)), isFalse);
    expect(nfse_dps.isValidId('${_cnpjId}0'), isFalse);
    expect(nfse_dps.isValidId('$_cnpjId${' ' * 212}'), isFalse);
  });

  test('parseId returns fields and strips the 000 prefix for CPF', () {
    final cnpj = nfse_dps.parseId(_cnpjId);
    expect(cnpj.municipalityCode, '3550308');
    expect(cnpj.inscType, '2');
    expect(cnpj.insc, '47300005000101');
    expect(cnpj.series, '00001');
    expect(cnpj.number, '000000000000001');

    final alnum = nfse_dps.parseId(_alnumId.toLowerCase());
    expect(alnum.insc, '12ABC34501DE35');

    final cpf = nfse_dps.parseId(_cpfId);
    expect(cpf.municipalityCode, '3550308');
    expect(cpf.inscType, '1');
    expect(cpf.insc, '12345678909');
    expect(cpf.series, '00001');
    expect(cpf.number, '000000000000001');
  });

  test('parseId throws invalid_input with rule nfseDps.R1', () {
    for (final bad in ['', 'bad', 'NFS${_cnpjId.substring(3)}']) {
      expect(
        () => nfse_dps.parseId(bad),
        _error(
          nfse_dps.ErrorKind.invalidInput,
          'nfseDps.parseId',
          'nfseDps.R1',
        ),
      );
    }
  });

  test('buildId trims, uppercases ASCII, and zero-pads fields', () {
    expect(
      nfse_dps.buildId(
        const nfse_dps.NfseDpsIdInput(
          municipalityCode: '3550308',
          inscType: '2',
          insc: '47300005000101',
          series: '1',
          number: '1',
        ),
      ),
      _cnpjId,
    );
    expect(
      nfse_dps.buildId(
        const nfse_dps.NfseDpsIdInput(
          municipalityCode: '\u00A03550308 ',
          inscType: ' 2 ',
          insc: ' 12abc34501de35 ',
          series: ' 1 ',
          number: ' 1 ',
        ),
      ),
      _alnumId,
    );
    expect(
      nfse_dps.buildId(
        const nfse_dps.NfseDpsIdInput(
          municipalityCode: '3550308',
          inscType: '1',
          insc: '12345678909',
          series: '1',
          number: '1',
        ),
      ),
      _cpfId,
    );
  });

  test('buildId throws invalid_input with rule nfseDps.R3 on bad fields', () {
    final cases = [
      ('355030', '2', '47300005000101', '1', '1'),
      ('3550308', '3', '47300005000101', '1', '1'),
      ('3550308', '1', '1234567890', '1', '1'),
      ('3550308', '1', '1234567890A', '1', '1'),
      ('3550308', '2', '4730000500010', '1', '1'),
      ('3550308', '2', '12ß3456789012', '1', '1'),
      ('3550308', '2', '47300005000101', '', '1'),
      ('3550308', '2', '47300005000101', '123456', '1'),
      ('3550308', '2', '47300005000101', '1', ''),
      ('3550308', '2', '47300005000101', '1', '1234567890123456'),
    ];
    for (final (mun, tp, insc, ser, num) in cases) {
      expect(
        () => nfse_dps.buildId(
          nfse_dps.NfseDpsIdInput(
            municipalityCode: mun,
            inscType: tp,
            insc: insc,
            series: ser,
            number: num,
          ),
        ),
        _error(
          nfse_dps.ErrorKind.invalidInput,
          'nfseDps.buildId',
          'nfseDps.R3',
        ),
      );
    }
    expect(
      const nfse_dps.NfseDpsIdInput(
        municipalityCode: '3550308',
        inscType: '2',
        insc: '47300005000101',
        series: '1',
        number: '1',
      ).toString(),
      contains('NfseDpsIdInput'),
    );
    expect(
      respond('{"fn":"nfseDps.buildId","args":[{"extra":"1"}]}'),
      contains('error'),
    );
  });
}
