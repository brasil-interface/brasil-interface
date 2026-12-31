/// CNES health facility types: 1 or 2 ASCII digits (left-zero-padded to 2
/// digits), checked against the 39 codes of the Ministério da Saúde Open Data
/// API (`/cnes/tipounidades`) (`cnesType.R1` to `cnesType.R4`).
///
/// Import with a prefix: `import 'package:brasil_interface/cnes_type.dart' as cnes_type;`
library;

import 'package:brasil_interface/src/generated/cnes_type_data.dart';
import 'package:brasil_interface/src/normalise.dart';

/// One CNES health facility type, as [get] and [list] return it
/// (`cnesType.R3`).
final class CnesTypeInfo {
  /// Creates the record of one facility type.
  const new({required this.code, required this.description});

  /// The canonical 2-digit ASCII code (`"01"` to `"85"`).
  final String code;

  /// The verbatim `descricao_tipo_unidade` from the Ministério da Saúde API.
  final String description;
}

// C-NORM-3: no separators. Leading and trailing whitespace is trimmed
// (C-NORM-2), and 1-digit values are left-zero-padded to 2 digits (cnesType.R1,
// DEC-750).
final Shape _shape = Shape(
  rule: 'cnesType.R1',
  separators: '',
  upper: false,
  pattern: RegExp(r'^[0-9]{1,2}$'),
);

CnesTypeInfo _info((String, String) row) =>
    CnesTypeInfo(code: row.$1, description: row.$2);

/// Whether [value] is one of the 39 CNES facility type codes, after R1
/// (`cnesType.R2`). Never throws for a bad value.
bool isValid(String value) => get(value) != null;

/// The record for a 1- or 2-digit CNES facility type code (left-zero-padded to
/// 2 digits), or `null` when malformed or not in the table (C-NULL-1). Never
/// throws for a bad value.
CnesTypeInfo? get(String value) {
  final s = canonical(value, _shape);
  if (s == null) return null;
  final code = s.padLeft(2, '0');
  for (final row in cnesTypeCnesType) {
    if (row.$1 == code) return _info(row);
  }
  return null;
}

/// All 39 CNES facility types, in ascending code order (`cnesType.R4`,
/// C-NULL-2).
List<CnesTypeInfo> list() => [for (final row in cnesTypeCnesType) _info(row)];
