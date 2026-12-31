import 'package:brasil_interface/sped.dart' as sped;
import 'package:test/test.dart';

Matcher _invalidInput() => throwsA(
  isA<sped.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', sped.ErrorKind.invalidInput)
      .having((e) => e.function, 'function', 'sped.checkStructure')
      .having((e) => e.rule, 'rule', 'sped.R1'),
);

void main() {
  test('accepts a valid SPED file with CRLF or no trailing newline', () {
    const content =
        '|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\r\n'
        '|9900|0000|1|\r\n'
        '|9900|9900|4|\r\n'
        '|9900|9990|1|\r\n'
        '|9900|9999|1|\r\n'
        '|9990|6|\r\n'
        '|9999|7|';
    final res = sped.checkStructure(content);
    expect(res.valid, isTrue);
    expect(res.lineCount, 7);
    expect(res.issues, isEmpty);
  });

  test('rejects empty and whitespace-only inputs (R1)', () {
    expect(() => sped.checkStructure(''), _invalidInput());
    expect(() => sped.checkStructure('   \r\n\t '), _invalidInput());
  });

  test('reports bad_framing and bad_register (R2)', () {
    const content =
        '|0000|018|0|01062026|30062026|EMPRESA|\n'
        'no-pipes\n'
        '|\n'
        '|abc1|foo|\n'
        '|9999|5|\n';
    final res = sped.checkStructure(content);
    expect(res.valid, isFalse);
    expect(res.lineCount, 5);
    expect(res.issues.map((i) => (i.line, i.register, i.code)), [
      (2, '', 'bad_framing'),
      (3, '', 'bad_framing'),
      (4, 'abc1', 'bad_register'),
    ]);
  });

  test('reports missing_opening and missing_closing (R3)', () {
    const content = '|0001|0|\n|9990|0|\n';
    final res = sped.checkStructure(content);
    expect(res.valid, isFalse);
    expect(res.issues.map((i) => (i.line, i.register, i.code)), [
      (1, '0001', 'missing_opening'),
      (2, '9990', 'missing_closing'),
      (2, '9990', 'block9_count_mismatch'),
    ]);
  });

  test('reports line_count_mismatch and block9_count_mismatch (R4, R5)', () {
    const content =
        '|0000|018|0|01062026|30062026|EMPRESA|\n'
        '|9990|abc|\n'
        '|9999|9|\n';
    final res = sped.checkStructure(content);
    expect(res.valid, isFalse);
    expect(res.issues.map((i) => (i.line, i.register, i.code)), [
      (2, '9990', 'block9_count_mismatch'),
      (3, '9999', 'line_count_mismatch'),
    ]);
  });

  test('reports register_count_mismatch (R6)', () {
    const content =
        '|0000|018|0|01062026|30062026|EMPRESA|\n'
        '|9900|0000|1|\n'
        '|9900|9900|3|\n'
        '|9900|9990|1|\n'
        '|9900|9999|1|\n'
        '|9990|6|\n'
        '|9999|7|\n';
    final res = sped.checkStructure(content);
    expect(res.valid, isFalse);
    expect(res.issues.single.line, 3);
    expect(res.issues.single.register, '9900');
    expect(res.issues.single.code, 'register_count_mismatch');
    expect(
      res.issues.single.message,
      'register 9900 count mismatch: declared 3, actual 4',
    );
  });

  test('validates DT_INI and DT_FIN dates including leap years (R7)', () {
    final leapOk = sped.checkStructure(
      '|0000|018|0|29022024|29022024|EMPRESA|\n|9999|2|\n',
    );
    expect(leapOk.valid, isTrue);

    final leapBad = sped.checkStructure(
      '|0000|018|0|29022025|01032025|EMPRESA|\n|9999|2|\n',
    );
    expect(leapBad.valid, isFalse);
    expect(leapBad.issues.single.code, 'invalid_date_range');
    expect(leapBad.issues.single.message, 'invalid DT_INI or DT_FIN date');

    final inverted = sped.checkStructure(
      '|0000|018|0|30062026|01062026|EMPRESA|\n|9999|2|\n',
    );
    expect(inverted.valid, isFalse);
    expect(inverted.issues.single.code, 'invalid_date_range');
    expect(inverted.issues.single.message, 'DT_INI is after DT_FIN');

    final non8 = sped.checkStructure(
      '|0000|018|0||30062026|EMPRESA|\n|9999|2|\n',
    );
    expect(non8.valid, isTrue);

    final short0000 = sped.checkStructure('|0000|\n|9999|2|\n');
    expect(short0000.valid, isTrue);
  });

  test('checks block closers x990 for non-9 blocks (R5)', () {
    const content =
        '|0000|018|0|01062026|30062026|EMPRESA|\n'
        '|0990|2|\n'
        '|C990|9|\n'
        '|9990|2|\n'
        '|9999|5|\n';
    final res = sped.checkStructure(content);
    expect(res.valid, isFalse);
    expect(res.issues.single.line, 3);
    expect(res.issues.single.register, 'C990');
    expect(res.issues.single.code, 'block_count_mismatch');
    expect(
      res.issues.single.message,
      'block C count mismatch: declared 9, actual 1',
    );
  });

  test('reports duplicate and missing 9900 register counts (R6)', () {
    const content =
        '|0000|018|0|01062026|30062026|EMPRESA|\n'
        '|9900|0000|1|\n'
        '|9900|0000|1|\n'
        '|9900|9900|3|\n'
        '|9999|5|\n';
    final res = sped.checkStructure(content);
    expect(res.valid, isFalse);
    expect(res.issues.map((i) => (i.line, i.register, i.code, i.message)), [
      (
        3,
        '9900',
        'duplicate_register_count',
        'duplicate 9900 count for register 0000',
      ),
      (
        0,
        '9999',
        'missing_register_count',
        'missing 9900 count for register 9999',
      ),
    ]);
  });
}
