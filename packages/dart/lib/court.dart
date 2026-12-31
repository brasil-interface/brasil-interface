/// Courts by the `J.TR` code of the CNJ case number: 107 codes, with name and
/// acronym (court.R1 to R7).
///
/// Import with a prefix: `import 'package:brasil_interface/court.dart' as court;`
library;

import 'package:brasil_interface/src/generated/court_data.dart';
import 'package:brasil_interface/src/normalise.dart';

/// A court or body, as [get] and [list] return it (R6).
final class CourtInfo {
  /// Creates the record of one code.
  const new({
    required this.code,
    required this.branch,
    required this.court,
    required this.acronym,
    required this.name,
  });

  /// The three digits of `J.TR`, with no separator, e.g. `826`.
  final String code;

  /// The branch of the judiciary, `J`: one digit.
  final String branch;

  /// The court inside the branch, `TR`: two digits.
  final String court;

  /// The acronym, e.g. `TJSP`. `TRE-SP` and `1ª CJM` are labels of this
  /// library (R3).
  final String acronym;

  /// The name in the CNJ directory of courts, or in Annex V for a military
  /// circuit (R2).
  final String name;
}

final Shape _shape = Shape(
  rule: 'court.R4',
  separators: '.- ',
  upper: false,
  pattern: RegExp(r'^[0-9]{3}$'),
);

/// Whether [value] is one of the 107 court codes of the CNJ (R5). Never throws
/// for a bad value.
bool isValid(String value) => get(value) != null;

/// The court of a `J.TR` code, or null when [value] is not one of the 107 codes
/// (R6, C-NULL-1). Never throws for a bad value.
CourtInfo? get(String value) {
  final code = canonical(value, _shape);
  if (code == null) return null;
  for (final row in courtCourt) {
    if (row.$1 == code) return _info(row);
  }
  return null;
}

/// The 107 courts and bodies, in ascending code order (R7).
List<CourtInfo> list() => [for (final row in courtCourt) _info(row)];

CourtInfo _info((String, String, String, String, String) row) => CourtInfo(
  code: row.$1,
  branch: row.$2,
  court: row.$3,
  acronym: row.$4,
  name: row.$5,
);
