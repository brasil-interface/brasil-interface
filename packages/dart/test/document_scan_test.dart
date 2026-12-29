import 'package:brasil_interface/document_scan.dart' as document_scan;
import 'package:test/test.dart';

const String cpfDigits = '17286809725';
const String cnpjText = '12.abc.345/01de-35';
const int max = 1000000;

Matcher documentError(String function) => throwsA(
  isA<document_scan.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', document_scan.ErrorKind.invalidInput)
      .having((e) => e.function, 'function', function)
      .having((e) => e.rule, 'rule', 'documentScan.R1'),
);

void main() {
  test('finds each document with its position in code points', () {
    final found = document_scan.find('😀 $cpfDigits, 😀$cnpjText');
    expect(found.map((m) => m.type), ['cpf', 'cnpj']);
    expect(found.map((m) => m.value), [cpfDigits, '12ABC34501DE35']);
    expect(found.map((m) => m.start), [2, 16]);
    expect(found.map((m) => m.end), [13, 34]);
  });

  test('masks each document and keeps the rest', () {
    expect(
      document_scan.mask('a $cpfDigits\n$cnpjText b'),
      'a ***.868.097-**\n**.***.***/****-** b',
    );
    expect(document_scan.mask('abc'), 'abc');
    expect(document_scan.mask(''), '');
  });

  test('goes on from the next position after a refused candidate', () {
    expect(document_scan.find('172.868.097-26.$cpfDigits'), hasLength(1));
    expect(document_scan.find('00000000000000 111.111.111-11'), isEmpty);
  });

  test('a candidate inside a longer number is refused (R4)', () {
    expect(document_scan.find('117286809725'), isEmpty);
    expect(document_scan.find('172868097251'), isEmpty);
  });

  test('refuses a CPF with spaces and finds a CNPJ without its dot', () {
    expect(document_scan.find('172 868 097 25'), isEmpty);
    expect(document_scan.find('47300005/0001-01'), hasLength(1));
  });

  test('refuses a lone surrogate with documentScan.R1', () {
    expect(
      () => document_scan.find('\uD800a'),
      documentError('documentScan.find'),
    );
    expect(
      () => document_scan.mask('\uD800a'),
      documentError('documentScan.mask'),
    );
  });

  test('takes 1,000,000 code points and refuses one more', () {
    const tail = ' $cpfDigits';
    final text = '😀' * (max - tail.length) + tail;
    expect(document_scan.find(text).single.end, max);
    expect(
      () => document_scan.find('$text '),
      documentError('documentScan.find'),
    );
    expect(
      () => document_scan.mask('$text '),
      documentError('documentScan.mask'),
    );
  });

  test('answers fast on text full of near matches', () {
    final watch = Stopwatch()..start();
    expect(document_scan.find('172.868.097-26.' * 60000), isEmpty);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
