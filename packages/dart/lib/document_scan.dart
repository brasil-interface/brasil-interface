/// Document scan: the CPFs and CNPJs in a text, and the text with them masked
/// (documentScan.R1 to R10).
///
/// Import with a prefix:
/// `import 'package:brasil_interface/document_scan.dart' as document_scan;`
library;

import 'package:brasil_interface/cnpj.dart' as cnpj;
import 'package:brasil_interface/cpf.dart' as cpf;
import 'package:brasil_interface/src/errors.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

const int _maxCodePoints = 1000000; // documentScan.R1
const String _cnpjMask =
    '**.***.***/****-**'; // R9: no source gives a CNPJ mask (DEC-403)

// R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with
// no ASCII letter or digit next to it.
final RegExp _candidate = RegExp(
  r'(?<![0-9A-Za-z])(?:([0-9A-Za-z]{2}\.?[0-9A-Za-z]{3}\.?[0-9A-Za-z]{3}/?[0-9A-Za-z]{4}-?[0-9]{2})|[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2})(?![0-9A-Za-z])',
);
final RegExp _zeros = RegExp(r'^0+$');

/// A CPF or CNPJ that [find] found in a text.
final class DocumentMatch {
  /// Creates one match.
  const new({
    required this.type,
    required this.value,
    required this.start,
    required this.end,
  });

  /// `cpf` or `cnpj`.
  final String type;

  /// The canonical form: 11 digits, or 14 characters in upper case.
  final String value;

  /// Position of the first character, in code points, from zero.
  final int start;

  /// Position right after the last character, in code points.
  final int end;
}

/// A match with its place as UTF-16 offsets.
typedef _Found = ({String type, String value, int from, int to});

BrasilInterfaceException _invalid(String fn, String problem) =>
    BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: $problem',
      rule: 'documentScan.R1',
    );

void _checkText(String fn, String text) {
  if (text.runes.length > _maxCodePoints) {
    throw _invalid(fn, 'text is over 1,000,000 code points');
  }
  // C-NORM-1: a lone surrogate is not text. A valid pair is one rune.
  if (text.runes.any((r) => r >= 0xD800 && r <= 0xDFFF)) {
    throw _invalid(fn, 'text has a lone surrogate');
  }
}

/// The first candidate at or after [from], or null.
RegExpMatch? _next(String text, int from) {
  for (final m in _candidate.allMatches(text, from)) {
    return m;
  }
  return null;
}

/// The matches of a text, left to right (R5, R6).
List<_Found> _scan(String fn, String text) {
  _checkText(fn, text);
  final found = <_Found>[];
  var from = 0;
  while (true) {
    final m = _next(text, from);
    if (m == null) return found;
    final isCnpj = m[1] != null;
    final value = isCnpj ? cnpj.parse(m[0]!) : cpf.parse(m[0]!);
    final valid = isCnpj ? cnpj.isValid(value) : cpf.isValid(value);
    if (valid && !_zeros.hasMatch(value)) {
      found.add((
        type: isCnpj ? 'cnpj' : 'cpf',
        value: value,
        from: m.start,
        to: m.end,
      ));
      from = m.end;
    } else {
      from = m.start + 1;
    }
  }
}

/// The CPFs and CNPJs of [text], in text order. A document written in another
/// form, such as with spaces, is not found, and about 1 in 100 other 11-digit
/// numbers passes as a CPF. Throws `invalid_input` for a text over 1,000,000
/// code points or with a lone surrogate (documentScan.R1).
List<DocumentMatch> find(String text) {
  const fn = 'documentScan.find';
  var index = 0;
  var position = 0;
  final out = <DocumentMatch>[];
  for (final f in _scan(fn, text)) {
    // Counts only the text since the last match, so the whole search is linear.
    final start = position + text.substring(index, f.from).runes.length;
    index = f.to;
    position = start + f.to - f.from;
    out.add(
      DocumentMatch(type: f.type, value: f.value, start: start, end: position),
    );
  }
  return out;
}

/// The text with each CPF as `***.ddd.ddd-**` and each CNPJ as
/// `**.***.***/****-**`. The rest does not change. Throws `invalid_input` as
/// [find] does.
String mask(String text) {
  var index = 0;
  final out = StringBuffer();
  for (final f in _scan('documentScan.mask', text)) {
    out
      ..write(text.substring(index, f.from))
      ..write(
        f.type == 'cpf' ? cpf.format(f.value, obfuscate: true) : _cnpjMask,
      );
    index = f.to;
  }
  out.write(text.substring(index));
  return out.toString();
}
