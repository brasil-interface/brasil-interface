/// National NFS-e DPS 45-character identifier (`TSIdDPS`, valid for v1.01 and
/// v1.02; nfseDps.R1 to nfseDps.R3).
///
/// Import with a prefix: `import 'package:brasil_interface/nfse_dps.dart' as nfse_dps;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/normalise.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// Input fields for [buildId] (`TSIdDPS`, nfseDps.R3).
final class NfseDpsIdInput {
  /// Creates the input fields of one DPS identifier.
  const new({
    required this.municipalityCode,
    required this.inscType,
    required this.insc,
    required this.series,
    required this.number,
  });

  /// The 7-digit IBGE municipality code (`cMun`).
  final String municipalityCode;

  /// `1` for CPF or `2` for CNPJ (`tpInsc`).
  final String inscType;

  /// The 11-digit CPF or 14-char CNPJ.
  final String insc;

  /// The 1-to-5-digit DPS series (`serie`).
  final String series;

  /// The 1-to-15-digit DPS number (`nDPS`).
  final String number;

  @override
  String toString() =>
      'NfseDpsIdInput(municipalityCode: $municipalityCode, '
      'inscType: $inscType, insc: $insc, series: $series, number: $number)';
}

/// Parsed fields of a National NFS-e DPS identifier (`TSIdDPS`, nfseDps.R2).
final class NfseDpsIdInfo {
  /// Creates the parsed info of one DPS identifier.
  const new({
    required this.municipalityCode,
    required this.inscType,
    required this.insc,
    required this.series,
    required this.number,
  });

  /// The 7-digit IBGE municipality code (`cMun`).
  final String municipalityCode;

  /// `1` for CPF or `2` for CNPJ (`tpInsc`).
  final String inscType;

  /// The 11-digit CPF (without the `000` prefix) or 14-char CNPJ.
  final String insc;

  /// The 5-digit DPS series (`serie`).
  final String series;

  /// The 15-digit DPS number (`nDPS`).
  final String number;
}

final Shape _shape = Shape(
  separators: ' ',
  upper: true,
  pattern: RegExp(r'^DPS[0-9]{7}(?:1000[0-9]{11}|2[0-9A-Z]{14})[0-9]{20}$'),
  rule: 'nfseDps.R1',
);

final RegExp _munPattern = RegExp(r'^[0-9]{7}$');
final RegExp _cpfPattern = RegExp(r'^[0-9]{11}$');
final RegExp _cnpjPattern = RegExp(r'^[0-9A-Z]{14}$');
final RegExp _seriesPattern = RegExp(r'^[0-9]{1,5}$');
final RegExp _numberPattern = RegExp(r'^[0-9]{1,15}$');

String _asciiUpper(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    out.writeCharCode(r >= 0x61 && r <= 0x7A ? r - 0x20 : r);
  }
  return out.toString();
}

BrasilInterfaceException _buildError(String detail) => BrasilInterfaceException(
  ErrorKind.invalidInput,
  'nfseDps.buildId',
  'nfseDps.buildId: $detail',
  rule: 'nfseDps.R3',
);

/// Whether [value] is a valid 45-char National NFS-e DPS identifier
/// (nfseDps.R1). Never throws for a bad value.
bool isValidId(String value) => canonical(value, _shape) != null;

/// Parses a valid 45-char DPS identifier into its fields (nfseDps.R1,
/// nfseDps.R2). Throws `invalid_input` (nfseDps.R1) when [value] is invalid.
NfseDpsIdInfo parseId(String value) {
  final s = canonicalOrThrow('nfseDps.parseId', value, _shape);
  final inscType = s.substring(10, 11);
  final rawInsc = s.substring(11, 25);
  return NfseDpsIdInfo(
    municipalityCode: s.substring(3, 10),
    inscType: inscType,
    insc: inscType == '1' ? rawInsc.substring(3) : rawInsc,
    series: s.substring(25, 30),
    number: s.substring(30, 45),
  );
}

/// Builds a 45-char National NFS-e DPS identifier from its fields (nfseDps.R3).
/// Throws `invalid_input` (nfseDps.R3) when any field is invalid.
String buildId(NfseDpsIdInput fields) {
  final mun = trim(fields.municipalityCode);
  final tp = trim(fields.inscType);
  final doc = _asciiUpper(trim(fields.insc));
  final ser = trim(fields.series);
  final num = trim(fields.number);

  if (!_munPattern.hasMatch(mun)) {
    throw _buildError('invalid municipalityCode');
  }
  final String paddedInsc;
  if (tp == '1') {
    if (!_cpfPattern.hasMatch(doc)) {
      throw _buildError('invalid CPF insc');
    }
    paddedInsc = '000$doc';
  } else if (tp == '2') {
    if (!_cnpjPattern.hasMatch(doc)) {
      throw _buildError('invalid CNPJ insc');
    }
    paddedInsc = doc;
  } else {
    throw _buildError('invalid inscType');
  }
  if (!_seriesPattern.hasMatch(ser) || !_numberPattern.hasMatch(num)) {
    throw _buildError('invalid series or number');
  }
  return 'DPS$mun$tp$paddedInsc${ser.padLeft(5, '0')}${num.padLeft(15, '0')}';
}
