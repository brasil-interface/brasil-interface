import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/json_limits.dart';
import 'package:test/test.dart';

/// Each body, and whether it may be parsed.
final List<(String, bool)> _bodies = [
  ('[' * 100 + ']' * 100, true),
  ('[' * 101 + ']' * 101, false),
  ('${'{"a":' * 101}1${'}' * 101}', false),
  ('[${'[],' * 101}1]', true),
  ('["${'[' * 101}"]', true),
  ('["\\"${'[' * 101}\\\\"]', true),
  ('[${'9' * 10000}]', true),
  ('[${'9' * 10001}]', false),
  ('9' * 10001, false),
  ('["${'9' * 10001}"]', true),
  ('["${'9' * 10001}",${'9' * 10001}]', false),
  ('[${'9' * 10001},"a"]', false),
  (r'["\ud83d\uDE00"]', true),
  (r'["\\ud800"]', true),
  (r'["\uD7ff"]', true),
  (r'["\ud800"]', false),
  (r'["\uDC00"]', false),
  (r'["\ude00\ud83d"]', false),
  (r'["\ud83dx"]', false),
  (r'["\uD83D\u0041"]', false),
  (r'["\n\ud83d\ud83d"]', false),
  ('"abc', true),
  (r'"abc\', true),
  ('', true),
];

void main() {
  test('a body has at most 100 levels, short numbers and whole pairs', () {
    for (final (body, ok) in _bodies) {
      final start = body.length < 40 ? body : body.substring(0, 40);
      expect(readable(body), ok, reason: start);
    }
  });

  test('a body that is not readable is no JSON', () {
    final deep = '[' * 101 + ']' * 101;
    expect(jsonOf(deep), isNull);
    expect(jsonOf(deep, numberKey: 'k'), isNull);
    expect(jsonOfSigned(deep), isNull);
  });
}
