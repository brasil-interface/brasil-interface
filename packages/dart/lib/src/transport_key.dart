import 'package:brasil_interface/cnpj.dart' as cnpj;
import 'package:brasil_interface/cpf.dart' as cpf;
import 'package:brasil_interface/src/digits.dart';
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/normalise.dart';

/// What differs between the CT-e key and the MDF-e key. Both number their
/// rules the same way (R1 to R17).
final class KeyKind {
  /// Creates the kind of one key.
  new(this.domain, this.models, this.firstYear)
    : shape = Shape(
        rule: '$domain.R4',
        separators: ' ',
        upper: true,
        pattern: _layout,
        steps: Steps(
          symbol: '$domain.R2',
          alphabet: '$domain.R4',
          length: '$domain.R1',
          chars: alnumUpper,
          size: 44,
        ),
      );

  /// `cteKey` or `mdfeKey`: the prefix of its functions and rules.
  final String domain;

  /// The emission types each model allows (R5, R16).
  final Map<String, String> models;

  /// The first year of the document (R13).
  final int firstYear;

  /// The shape before the model check (R1 to R4).
  final Shape shape;
}

/// The fields of a valid key, by position (R7).
final class KeyFields {
  /// Creates the fields of one key.
  const new({
    required this.uf,
    required this.yearMonth,
    required this.issuer,
    required this.model,
    required this.series,
    required this.number,
    required this.emissionType,
    required this.numericCode,
    required this.checkDigit,
  });

  /// Positions 1-2: the IBGE code of the UF of the issuer (cUF).
  final String uf;

  /// Positions 3-6 (AAMM) as `YYYY-MM`, with the year read as `20AA`.
  final String yearMonth;

  /// Positions 7-20: the issuer CNPJ, which may have letters, or a CPF after
  /// three zeros.
  final String issuer;

  /// Positions 21-22: the model.
  final String model;

  /// Positions 23-25.
  final String series;

  /// Positions 26-34.
  final String number;

  /// Position 35: the type of emission.
  final String emissionType;

  /// Positions 36-43: the numeric code.
  final String numericCode;

  /// Position 44: the check digit (R6).
  final String checkDigit;
}

final RegExp _layout = RegExp(r'^[0-9]{6}[A-Z0-9]{12}[0-9]{26}$');
const String _mask = 'dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd';
// The 27 IBGE codes of the UFs (R12).
final RegExp _uf = RegExp(r'^(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])$');
final RegExp _yearMonth = RegExp(r'^20[0-9]{2}-(?:0[1-9]|1[0-2])$');
final RegExp _paddedCpf = RegExp(r'^000[0-9]{11}$');
final RegExp _zeros = RegExp(r'^0+$');
final RegExp _series = RegExp(r'^[0-9]{1,3}$');
final RegExp _number = RegExp(r'^(?!0+$)[0-9]{1,9}$');
final RegExp _numericCode = RegExp(r'^[0-9]{8}$');

/// The fields `build` reads, in the order they are checked, with their rules
/// (R11).
const List<(String, String)> _order = [
  ('uf', 'R12'),
  ('yearMonth', 'R13'),
  ('issuer', 'R14'),
  ('model', 'R5'),
  ('series', 'R15'),
  ('number', 'R15'),
  ('emissionType', 'R16'),
  ('numericCode', 'R17'),
];

/// Whether position 44 is the check digit of the first 43 characters (R6).
bool _checkDigitOk(String s) =>
    valueAt(s, 43) == keyCheckDigit(s.substring(0, 43));

/// [value] in canonical form (R1 to R4), of a model of [kind] (R5). Throws
/// `invalid_input` with the rule it breaks.
String _keyOrThrow(String fn, String value, KeyKind kind) {
  final s = canonicalOrThrow(fn, value, kind.shape);
  if (!kind.models.containsKey(s.substring(20, 22))) {
    throw BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: model is not one of this kind',
      rule: '${kind.domain}.R5',
    );
  }
  return s;
}

/// Whether [value] is a key of [kind]: the shape, the model and the check
/// digit all right. Never throws for a bad value.
bool isValidKey(KeyKind kind, String value) {
  final s = canonical(value, kind.shape);
  return s != null &&
      kind.models.containsKey(s.substring(20, 22)) &&
      _checkDigitOk(s);
}

/// Formats [value] in groups of four separated by spaces (R9). Checks the
/// shape and the model only, not the check digit.
String formatKey(KeyKind kind, String value) =>
    mask(_mask, _keyOrThrow('${kind.domain}.format', value, kind));

/// The 44-character canonical form of [value] (R10). Checks the shape and the
/// model only, not the check digit.
String parseKey(KeyKind kind, String value) =>
    _keyOrThrow('${kind.domain}.parse', value, kind);

/// The fields of a valid key of [kind]. Throws `invalid_input` for a bad shape
/// or model, and `invalid_check_digit` (R6) for a wrong check digit.
KeyFields readKey(KeyKind kind, String value) {
  final fn = '${kind.domain}.getInfo';
  final s = _keyOrThrow(fn, value, kind);
  if (!_checkDigitOk(s)) {
    throw BrasilInterfaceException(
      ErrorKind.invalidCheckDigit,
      fn,
      '$fn: check digit does not match',
      rule: '${kind.domain}.R6',
    );
  }
  return KeyFields(
    uf: s.substring(0, 2),
    yearMonth: '20${s.substring(2, 4)}-${s.substring(4, 6)}',
    issuer: s.substring(6, 20),
    model: s.substring(20, 22),
    series: s.substring(22, 25),
    number: s.substring(25, 34),
    emissionType: s.substring(34, 35),
    numericCode: s.substring(35, 43),
    checkDigit: s.substring(43),
  );
}

/// The 14 characters of an issuer: a CNPJ, or a CPF after three zeros. Null
/// when it is neither, or all zeros (R14).
String? _issuerOf(String value) {
  if (cnpj.isValid(value)) {
    final company = cnpj.parse(value);
    return _zeros.hasMatch(company) ? null : company;
  }
  final person = _paddedCpf.hasMatch(value) ? value.substring(3) : value;
  return cpf.isValid(person) ? '000${cpf.parse(person)}' : null;
}

/// The characters `build` writes for [s] in field [name], or null when [s]
/// breaks its rule. [body] is the key so far, which holds the model (R5)
/// before the emission type is read.
String? _read(String name, String s, KeyKind kind, String body) =>
    switch (name) {
      'uf' => _uf.hasMatch(s) ? s : null,
      'yearMonth' =>
        _yearMonth.hasMatch(s) && int.parse(s.substring(0, 4)) >= kind.firstYear
            ? s.substring(2, 4) + s.substring(5)
            : null,
      'issuer' => _issuerOf(s),
      'model' => kind.models.containsKey(s) ? s : null,
      'series' => _series.hasMatch(s) ? s.padLeft(3, '0') : null,
      'number' => _number.hasMatch(s) ? s.padLeft(9, '0') : null,
      'emissionType' =>
        s.length == 1 &&
                (kind.models[body.substring(20, 22)]?.contains(s) ?? false)
            ? s
            : null,
      // numericCode: the last field, so the default.
      _ => _numericCode.hasMatch(s) ? s : null,
    };

/// A key of [kind] from [fields], keyed by the spec names of the fields, with
/// its check digit (R11). The first wrong field throws `invalid_argument`
/// with its rule. The model comes in [fields] too.
String buildKey(KeyKind kind, Map<String, String> fields) {
  final fn = '${kind.domain}.build';
  final body = StringBuffer();
  for (final (name, rule) in _order) {
    final text = _read(name, fields[name]!, kind, body.toString());
    if (text == null) {
      throw badArgument(fn, name, '${kind.domain}.$rule', 'bad $name');
    }
    body.write(text);
  }
  final key = body.toString();
  return '$key${keyCheckDigit(key)}';
}
