// The check digits of a CNPJ (cnpj.R7), a CPF and an NF-e key: this package
// does not depend on the core one.
import 'package:brasil_interface_apis/src/text.dart';

final RegExp _cnpj = RegExp(r'^[0-9A-Z]{12}[0-9]{2}$');
final RegExp _cpf = RegExp(r'^(?!([0-9])\1*$)[0-9]{11}$');
final RegExp _nfeKey = RegExp(r'^[0-9]{6}[0-9A-Z]{12}[0-9]{26}$');

/// The 14 characters of a valid CNPJ, letters included, or null.
String? cnpjOf(String value) =>
    _checked(_bare(value, RegExp('[ ./-]')), _cnpj, count: 2, cycle: 8);

/// The 11 digits of a valid CPF, or null. Eleven equal digits are no CPF.
String? cpfOf(String value) =>
    _checked(_bare(value, RegExp('[ .-]')), _cpf, count: 2, cycle: 10);

/// The 44 characters of a valid NF-e key of any model, or null.
String? nfeKeyOf(String value) =>
    _checked(_bare(value, ' '), _nfeKey, count: 1, cycle: 8);

/// Whether [text] is 6 digits, 12 digits or capital letters, and 26 digits
/// (receivedInvoice.R8).
bool hasKeyShape(String text) => _nfeKey.hasMatch(text);

/// [value] without its mask, in capital letters, or empty when it has over 256
/// characters (C-NORM-8).
String _bare(String value, Pattern separators) => value.runes.length > 256
    ? ''
    : trim(value)
          .replaceAll(separators, '')
          // Not toUpperCase: it makes an ASCII letter of some others.
          .replaceAllMapped(RegExp('[a-z]'), (m) => m[0]!.toUpperCase());

/// [text] when it has this shape and its last [count] characters are the check
/// digits of what comes before each, else null.
String? _checked(
  String text,
  RegExp shape, {
  required int count,
  required int cycle,
}) {
  if (!shape.hasMatch(text)) return null;
  for (var at = text.length - count; at < text.length; at++) {
    if (text[at] != _digit(text.substring(0, at), cycle)) return null;
  }
  return text;
}

/// The mod-11 digit. The weights start at 2 on the right, and again after
/// [cycle].
String _digit(String body, int cycle) {
  var total = 0;
  for (var i = 0; i < body.length; i++) {
    final value = body.codeUnitAt(body.length - 1 - i) - 0x30;
    total += value * (i % cycle + 2);
  }
  final rest = total % 11;
  return rest < 2 ? '0' : '${11 - rest}';
}
