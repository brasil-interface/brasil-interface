/// The parts of a Pix request that pixCharge, pixPayment and pixAutomatic
/// share: the JSON quoting, the amounts, the texts and the document of the
/// payer (pixCharge.R2, R3, R5, R6). Internal: the package does not export it.
library;

import 'package:brasil_interface/cnpj.dart' as cnpj;
import 'package:brasil_interface/cpf.dart' as cpf;
import 'package:brasil_interface/src/errors.dart';

final RegExp _money = RegExp(r'^(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?$'); // R5
// UTF-8 cannot carry half of a surrogate pair, so it is not text (DEC-414).
final RegExp _loneSurrogate = RegExp(r'\p{Cs}', unicode: true);
final RegExp _control = RegExp(r'\p{Cc}', unicode: true); // R2
final RegExp _quoted = RegExp(r'["\\]'); // R3

/// The error for a bad field of [fn]. [rule] is a rule of the domain of [fn],
/// such as `R5`.
BrasilInterfaceException fieldBad(String fn, String field, String rule) {
  final domain = fn.split('.').first;
  return badArgument(fn, field, '$domain.$rule', 'bad $field');
}

/// [text] as a JSON string: only `"` and `\` take a `\` before them (R3).
String quote(String text) =>
    '"${text.replaceAllMapped(_quoted, (m) => '\\${m[0]}')}"';

/// [text] in hundredths, when it is an amount above zero (R5), else null.
int? centsOf(String text) {
  final m = _money.firstMatch(text);
  if (m == null) return null;
  final value = int.parse(m[1]! + (m[2] ?? '').padRight(2, '0'));
  return value > 0 ? value : null;
}

/// [value] in hundredths as a JSON string with two places (R5).
String money2(int value) =>
    '"${value ~/ 100}.${(value % 100).toString().padLeft(2, '0')}"';

/// The `cpf` or `cnpj` member of the payer, without the mask (R6). A document
/// that is neither breaks [rule].
String documentMember(String fn, String id, String rule) {
  if (cpf.isValid(id)) return '"cpf":"${cpf.parse(id)}"';
  if (cnpj.isValid(id)) return '"cnpj":"${cnpj.parse(id)}"';
  throw fieldBad(fn, 'payerTaxId', rule);
}

/// Text of 1 to [max] characters as a JSON string. A length outside that
/// breaks [rule]. A control character breaks [control] when it is given, else
/// [rule] (R2, R4, R7, R9).
String fieldText(
  String fn,
  String field,
  String rule,
  int max,
  String value, {
  String? control,
}) {
  if (_loneSurrogate.hasMatch(value)) {
    // The rule of a field that is not text.
    throw fieldBad(fn, field, fn.startsWith('pixPayment.') ? 'R1' : 'R3');
  }
  final length = value.runes.length;
  if (length < 1 || length > max) throw fieldBad(fn, field, rule);
  if (_control.hasMatch(value)) throw fieldBad(fn, field, control ?? rule);
  return quote(value);
}
