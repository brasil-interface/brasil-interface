/// NF-e/NFC-e SEFAZ status and rejection codes (cStat): 3 digits, checked
/// against the 612 codes of MOC 7.0 Anexo I §4.4 (nfeRejection.R1 to R3).
///
/// Import with a prefix: `import 'package:brasil_interface/nfe_rejection.dart' as nfe_rejection;`
library;

import 'package:brasil_interface/src/generated/nfe_rejection_data.dart';
import 'package:brasil_interface/src/normalise.dart';

/// What [get] returns for a code of the table.
final class NfeRejectionInfo {
  /// Creates the record of one code.
  const new({
    required this.code,
    required this.category,
    required this.message,
    required this.fix,
  });

  /// The three-digit cStat code.
  final String code;

  /// The status category: `processing`, `rejected`, or `denied`.
  final String category;

  /// The official description from MOC 7.0 Anexo I.
  final String message;

  /// Actionable guidance derived from the official MOC 7.0 rule for common
  /// codes, or null for the rest.
  final String? fix;
}

// C-NORM-3: the ASCII space is the only separator. A dot, a hyphen or any other
// character is invalid (R1).
final Shape _shape = Shape(
  rule: 'nfeRejection.R1',
  separators: ' ',
  upper: false,
  pattern: RegExp(r'^[0-9]{3}$'),
);

/// Whether [value] is one of the 612 codes of the table, after R1 (R2). Never
/// throws for a bad value.
bool isValid(String value) => get(value) != null;

/// The record of a code, or null when [value] is not one of the 612 codes
/// (C-NULL-1). Never throws for a bad value.
NfeRejectionInfo? get(String value) {
  final s = canonical(value, _shape);
  if (s == null) return null;
  for (final row in nfeRejectionNfeRejection) {
    if (row.$1 == s) {
      return NfeRejectionInfo(
        code: row.$1,
        category: row.$2,
        message: row.$3,
        fix: row.$4,
      );
    }
  }
  return null;
}
