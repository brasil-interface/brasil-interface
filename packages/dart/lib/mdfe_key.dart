/// MDF-e access key (chave de acesso do MDF-e): 44 characters, the layout of
/// the NF-e key, a model of 58, and a check digit. Positions 7-18 may be
/// letters (the alphanumeric CNPJ).
///
/// Import with a prefix: `import 'package:brasil_interface/mdfe_key.dart' as mdfe_key;`
library;

import 'package:brasil_interface/cnpj.dart' as cnpj;
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/transport_key.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

final RegExp _personSeries = RegExp(r'^9[2-6][0-9]$');
final KeyKind _kind = KeyKind('mdfeKey', {'58': '123'}, 2012);

/// What [getInfo] returns for a valid MDF-e access key.
typedef MdfeKeyInfo = KeyFields;

/// What [build] writes into an MDF-e access key. Every field is required and
/// text. The model is always 58, so it is not a field.
final class MdfeKeyInput {
  /// Creates the fields of one key.
  const new({
    required this.uf,
    required this.yearMonth,
    required this.issuer,
    required this.series,
    required this.number,
    required this.emissionType,
    required this.numericCode,
  });

  /// The IBGE code of the UF of the issuer, such as `35` (R12).
  final String uf;

  /// The month of issue, `YYYY-MM`, from 2012 (R13).
  final String yearMonth;

  /// A valid CNPJ or CPF, masked or not (R14).
  final String issuer;

  /// 1 to 3 digits (R15): 920 to 969 for a CPF, unless [emissionType] is 3, and
  /// never for a CNPJ (R18).
  final String series;

  /// 1 to 9 digits, not zero (R15).
  final String number;

  /// The type of emission: `1`, `2` or `3` (R16).
  final String emissionType;

  /// The 8 digits the issuer drew (R17).
  final String numericCode;
}

/// Tells whether [value] is an MDF-e access key: 44 characters after
/// normalisation, the layout of R4, a model of R5 and the check digit of R6
/// right. Never throws for a bad value.
bool isValid(String value) => isValidKey(_kind, value);

/// Formats [value] in groups of four separated by spaces (R9). Throws
/// `invalid_input` for a bad shape or model. Does not check the check digit.
String format(String value) => formatKey(_kind, value);

/// The 44-character canonical form of [value] (R10). Throws `invalid_input`
/// for a bad shape or model. Does not check the check digit.
String parse(String value) => parseKey(_kind, value);

/// The fields of a valid MDF-e access key. Throws `invalid_input` for a bad
/// shape or model, and `invalid_check_digit` (R6) for a wrong check digit.
MdfeKeyInfo getInfo(String value) => readKey(_kind, value);

/// Builds an MDF-e access key from [fields] and computes the check digit
/// (R11). Throws `invalid_argument` for the first field that is wrong, with its
/// rule and its name.
String build(MdfeKeyInput fields) {
  final key = buildKey(_kind, {
    'uf': fields.uf,
    'yearMonth': fields.yearMonth,
    'issuer': fields.issuer,
    'model': '58',
    'series': fields.series,
    'number': fields.number,
    'emissionType': fields.emissionType,
    'numericCode': fields.numericCode,
  });
  if (!_seriesFits(key, company: cnpj.isValid(fields.issuer))) {
    throw badArgument(
      'mdfeKey.build',
      'series',
      'mdfeKey.R18',
      'the series does not fit the issuer',
    );
  }
  return key;
}

/// Whether the series of [key] is one of a company, or of a person: 920 to
/// 969, or any in the emission type 3 (R18).
bool _seriesFits(String key, {required bool company}) {
  final reserved = _personSeries.hasMatch(key.substring(22, 25));
  return company ? !reserved : reserved || key[34] == '3';
}
