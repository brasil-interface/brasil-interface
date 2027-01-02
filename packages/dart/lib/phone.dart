/// Phone number (telefone): a DDD and a fixed (8 digits) or mobile (9 digits)
/// subscriber number, under the Anatel numbering plan.
///
/// Import with a prefix: `import 'package:brasil_interface/phone.dart' as phone;`
library;

import 'package:brasil_interface/src/digits.dart';
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/generated/phone_data.dart';
import 'package:brasil_interface/src/iso_date.dart';
import 'package:brasil_interface/src/normalise.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

// Separators (C-NORM-3): parentheses, hyphen and space. `+` is never a
// separator (phone.R2).
final Shape _shape = Shape(
  rule: 'phone.R1',
  separators: '() -',
  upper: false,
  pattern: RegExp(r'^[0-9]{10,11}$'),
  steps: const Steps(
    symbol: 'phone.R2',
    alphabet: 'phone.R1',
    length: 'phone.R1',
    chars: digits,
  ),
);

final RegExp _service = RegExp(r'^(?:300|303|500|800|900)[0-9]{7}$');
final List<String> _ddds = phoneAreaCodes.keys.toList();

/// The kind of subscriber of a canonical number, or null when no prefix fits
/// (R4, R5, R18). Only the prefixes that hold on [date] count, or every prefix
/// without one (R17).
String? _kindOf(String s, [String? date]) {
  final isLandline = s.length == 10;
  for (final (kind, prefix, from, until) in phoneSubscribers) {
    if ((kind == 'landline') == isLandline &&
        s.startsWith(prefix, 2) &&
        (date == null ||
            (from ?? date).compareTo(date) <= 0 &&
                date.compareTo(until ?? date) <= 0)) {
      return kind;
    }
  }
  return null;
}

/// `DD NNNN-NNNN` for a fixed number, `DD NNNNN-NNNN` for 9 digits (R10).
String _display(String s) =>
    mask(s.length == 10 ? 'dd dddd-dddd' : 'dd ddddd-dddd', s);

/// The error for `removeInternationalDialingCode` when nothing is left (R9).
BrasilInterfaceException _noNumber(String why) => BrasilInterfaceException(
  ErrorKind.invalidInput,
  'phone.removeInternationalDialingCode',
  'phone.removeInternationalDialingCode: $why',
  rule: 'phone.R9',
);

/// The kind of subscriber of a valid number, or null. Checks [asOf] first
/// (R19).
String? _validKind(String fn, String value, String? asOf) {
  if (asOf != null && parseDay(asOf) == null) {
    throw badArgument(fn, 'asOf', 'C-OPT-2', 'asOf is not an ISO date');
  }
  final s = canonical(value, _shape);
  return s != null && phoneAreaCodes.containsKey(s.substring(0, 2))
      ? _kindOf(s, asOf)
      : null;
}

/// Whether [value] is a valid phone number: a DDD from the table and a valid
/// subscriber number (R1-R6, R8). [asOf] is an ISO date: only the prefixes
/// that hold on that day count (R19). Without it, a number counts if it is
/// valid before or after 1 March 2027 (R17). Never throws for a bad value; a
/// bad [asOf] is `invalid_argument`.
bool isValid(String value, {String? asOf}) =>
    _validKind('phone.isValid', value, asOf) != null;

/// Whether [value] is a valid fixed (landline) number (R13), on [asOf] when
/// given.
bool isValidLandline(String value, {String? asOf}) =>
    _validKind('phone.isValidLandline', value, asOf) == 'landline';

/// Whether [value] is a valid mobile number (R14), on [asOf] when given.
bool isValidMobile(String value, {String? asOf}) =>
    _validKind('phone.isValidMobile', value, asOf) == 'mobile';

/// Whether [value] is a CNG service number: 10 digits after trim and
/// separators, in series 300, 303, 500, 800 or 900 (R15). No DDD check, and a
/// 3-digit utility code is not accepted (R16). Never throws for a bad value.
bool isValidService(String value) {
  final s = canonical(value, _shape);
  return s != null && _service.hasMatch(s);
}

/// The canonical form after the shape (R1, R2) and subscriber (R4, R5, R18)
/// checks, with no DDD check.
String _checked(String fn, String value) {
  final s = canonicalOrThrow(fn, value, _shape);
  if (_kindOf(s) == null) {
    throw BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: subscriber shape is wrong',
      rule: s.length == 11 ? 'phone.R4' : 'phone.R5',
    );
  }
  return s;
}

/// Formats as `DD NNNN-NNNN` (fixed) or `DD NNNNN-NNNN` (9 digits). Checks the
/// shape and the subscriber rule only, not the DDD (R10). Throws
/// [BrasilInterfaceException] (`invalid_input`) otherwise.
String format(String value) => _display(_checked('phone.format', value));

/// The canonical form (digits only, DDD and subscriber) of a value that passes
/// the checks of [format], without the DDD check (R11). Throws
/// [BrasilInterfaceException] (`invalid_input`) otherwise.
String parse(String value) => _checked('phone.parse', value);

/// Removes a leading `+55` and the blanks after it (R9). Any other value comes
/// back trimmed and unchanged. Throws [BrasilInterfaceException]
/// (`invalid_input`) for an empty value, or one with nothing after `+55`.
String removeInternationalDialingCode(String value) {
  final t = bounded(value);
  if (t == null || t.isEmpty) throw _noNumber('value is empty');
  if (!t.startsWith('+55')) return t;
  final rest = trim(t.substring(3));
  if (rest.isEmpty) throw _noNumber('nothing after +55');
  return rest;
}

/// Generates a valid mobile phone number: a random DDD from the table and a
/// subscriber starting with 9. Test data only: a generated number can belong
/// to a real person.
String generate({bool formatted = false}) {
  final s = '${_ddds[randomIndex(_ddds.length)]}9${randomChars(8, digits)}';
  return formatted ? _display(s) : s;
}
