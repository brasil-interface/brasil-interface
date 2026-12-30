/// NF-e/NFC-e SEFAZ status and rejection codes (cStat): 3 or 4 digits, checked
/// against the 1,113 codes of MOC 7.0 Anexo I §4.4 and in-force NTs through
/// 2026-12-24 (including NT 2025.002 v1.62) (nfeRejection.R1 to R3).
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

  /// The three- or four-digit cStat code.
  final String code;

  /// The status category: `processing`, `rejected`, or `denied`.
  final String category;

  /// The official description from MOC 7.0 Anexo I or an in-force NT.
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
  pattern: RegExp(r'^[0-9]{3,4}$'),
);

/// Whether [value] is one of the 1,113 codes of the bundled table, after R1
/// (R2). Returns false for a bad value or a newer SEFAZ code not yet in the
/// bundled table. Never throws.
bool isValid(String value) => get(value) != null;

/// The record of a code, or null when [value] is not one of the 1,113 codes
/// (C-NULL-1), including a newer SEFAZ code not yet in the bundled table. Never
/// throws for a bad value.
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
