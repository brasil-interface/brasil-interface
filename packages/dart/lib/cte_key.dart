/// CT-e access key (chave de acesso do CT-e): 44 characters, the layout of the
/// NF-e key, a model of 57, 64 or 67, and a check digit. Positions 7-18 may be
/// letters (the alphanumeric CNPJ).
///
/// Import with a prefix: `import 'package:brasil_interface/cte_key.dart' as cte_key;`
library;

import 'package:brasil_interface/src/transport_key.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

final KeyKind _kind = KeyKind('cteKey', {
  '57': '134578',
  '64': '1278',
  '67': '1578',
}, 2009);

/// What [getInfo] returns for a valid CT-e access key.
typedef CteKeyInfo = KeyFields;

/// What [build] writes into a CT-e access key. Every field is required and
/// text.
final class CteKeyInput {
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
  });

  /// The IBGE code of the UF of the issuer, such as `35` (R12).
  final String uf;

  /// The month of issue, `YYYY-MM`, from 2009 (R13).
  final String yearMonth;

  /// A valid CNPJ or CPF, masked or not (R14).
  final String issuer;

  /// `57` (CT-e), `64` (GTV-e) or `67` (CT-e OS) (R5).
  final String model;

  /// 1 to 3 digits (R15).
  final String series;

  /// 1 to 9 digits, not zero (R15).
  final String number;

  /// The type of emission, one the model has (R16).
  final String emissionType;

  /// The 8 digits the issuer drew (R17).
  final String numericCode;
}

/// Tells whether [value] is a CT-e access key: 44 characters after
/// normalisation, the layout of R4, a model of R5 and the check digit of R6
/// right. Never throws for a bad value.
bool isValid(String value) => isValidKey(_kind, value);

/// Formats [value] in groups of four separated by spaces (R9). Throws
/// `invalid_input` for a bad shape or model. Does not check the check digit.
String format(String value) => formatKey(_kind, value);

/// The 44-character canonical form of [value] (R10). Throws `invalid_input`
/// for a bad shape or model. Does not check the check digit.
String parse(String value) => parseKey(_kind, value);

/// The fields of a valid CT-e access key. Throws `invalid_input` for a bad
/// shape or model, and `invalid_check_digit` (R6) for a wrong check digit.
CteKeyInfo getInfo(String value) => readKey(_kind, value);

/// Builds a CT-e access key from [fields] and computes the check digit (R11).
/// Throws `invalid_argument` for the first field that is wrong, with its rule
/// and its name.
String build(CteKeyInput fields) => buildKey(_kind, {
  'uf': fields.uf,
  'yearMonth': fields.yearMonth,
  'issuer': fields.issuer,
  'model': fields.model,
  'series': fields.series,
  'number': fields.number,
  'emissionType': fields.emissionType,
  'numericCode': fields.numericCode,
});
