/// SPED EFD offline structural checker (sped.R1 to sped.R7).
///
/// Import with a prefix:
/// `import 'package:brasil_interface/sped.dart' as sped;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/normalise.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// One structural issue found in an unsigned SPED EFD-ICMS/IPI file.
final class SpedIssue {
  /// Creates one structural issue.
  const new({
    required this.line,
    required this.register,
    required this.code,
    required this.message,
  });

  /// 1-based line number where the issue was found.
  final int line;

  /// Register code associated with the issue, or empty string if unavailable.
  final String register;

  /// Machine-readable issue code.
  final String code;

  /// Human-readable description of the issue.
  final String message;
}

/// Result of [checkStructure].
final class SpedCheckResult {
  /// Creates a check result.
  const new({
    required this.valid,
    required this.lineCount,
    required this.issues,
  });

  /// Whether the file has no structural issues.
  final bool valid;

  /// Total number of lines in the file.
  final int lineCount;

  /// Structural issues found in the file.
  final List<SpedIssue> issues;
}

typedef _ParsedLine = ({int lineNo, String register, List<String> fields});

final RegExp _regRe = RegExp(r'^[0-9A-Z]{4}$');
final RegExp _digitsRe = RegExp(r'^[0-9]+$');
final RegExp _date8Re = RegExp(r'^([0-9]{2})([0-9]{2})([0-9]{4})$');

bool _isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

int _daysInMonth(int y, int m) {
  if (m == 2) return _isLeap(y) ? 29 : 28;
  return m == 4 || m == 6 || m == 9 || m == 11 ? 30 : 31;
}

int? _parseDdmmyyyy(String s) {
  final m = _date8Re.firstMatch(s);
  if (m == null) return null;
  final d = int.parse(m[1]!);
  final mo = int.parse(m[2]!);
  final y = int.parse(m[3]!);
  if (y < 1 || mo < 1 || mo > 12 || d < 1 || d > _daysInMonth(y, mo)) {
    return null;
  }
  return y * 10000 + mo * 100 + d;
}

int _parseCount(String raw) =>
    _digitsRe.hasMatch(raw) ? (int.tryParse(raw) ?? -1) : -1;

/// Checks the envelope structure and line/register counts of an unsigned
/// pipe-delimited SPED EFD-ICMS/IPI file (before digital signing). Throws
/// `invalid_input` for an empty or whitespace-only string (sped.R1).
SpedCheckResult checkStructure(String value) {
  const fn = 'sped.checkStructure';
  if (trim(value).isEmpty) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      'SPED content must be a non-empty string',
      rule: 'sped.R1',
    );
  }

  final normalized = value.replaceAll('\r\n', '\n');
  final trimmed = normalized.endsWith('\n')
      ? normalized.substring(0, normalized.length - 1)
      : normalized;
  final lines = trimmed.split('\n');
  final lineCount = lines.length;
  final issues = <SpedIssue>[];
  final counts = <String, int>{};
  final blockCounts = <String, int>{};
  final parsed = <_ParsedLine>[];

  for (var i = 0; i < lineCount; i++) {
    final raw = lines[i];
    final lineNo = i + 1;
    if (!raw.startsWith('|') || !raw.endsWith('|') || raw.length < 2) {
      issues.add(
        SpedIssue(
          line: lineNo,
          register: '',
          code: 'bad_framing',
          message: "line must start and end with '|'",
        ),
      );
      continue;
    }
    final fields = raw.substring(1, raw.length - 1).split('|');
    final reg = fields[0];
    if (!_regRe.hasMatch(reg)) {
      issues.add(
        SpedIssue(
          line: lineNo,
          register: reg,
          code: 'bad_register',
          message: 'invalid register code: $reg',
        ),
      );
      continue;
    }
    counts[reg] = (counts[reg] ?? 0) + 1;
    final blk = reg[0];
    blockCounts[blk] = (blockCounts[blk] ?? 0) + 1;
    parsed.add((lineNo: lineNo, register: reg, fields: fields));
  }

  final first = parsed.isEmpty ? null : parsed.first;
  if (first == null || first.lineNo != 1 || first.register != '0000') {
    issues.add(
      SpedIssue(
        line: 1,
        register: first?.register ?? '',
        code: 'missing_opening',
        message: 'first line must be register 0000',
      ),
    );
  }
  final last = parsed.isEmpty ? null : parsed.last;
  if (last == null || last.lineNo != lineCount || last.register != '9999') {
    issues.add(
      SpedIssue(
        line: lineCount,
        register: last?.register ?? '',
        code: 'missing_closing',
        message: 'last line must be register 9999',
      ),
    );
  }

  final seen9900 = <String>{};
  final has9900 = (counts['9900'] ?? 0) > 0;

  for (final row in parsed) {
    switch (row.register) {
      case '0000':
        final dtIniRaw = row.fields.length > 3 ? row.fields[3] : '';
        final dtFinRaw = row.fields.length > 4 ? row.fields[4] : '';
        if (_date8Re.hasMatch(dtIniRaw) && _date8Re.hasMatch(dtFinRaw)) {
          final ini = _parseDdmmyyyy(dtIniRaw);
          final fin = _parseDdmmyyyy(dtFinRaw);
          if (ini == null || fin == null) {
            issues.add(
              SpedIssue(
                line: row.lineNo,
                register: '0000',
                code: 'invalid_date_range',
                message: 'invalid DT_INI or DT_FIN date',
              ),
            );
          } else if (ini > fin) {
            issues.add(
              SpedIssue(
                line: row.lineNo,
                register: '0000',
                code: 'invalid_date_range',
                message: 'DT_INI is after DT_FIN',
              ),
            );
          }
        }
      case '9900':
        final target = row.fields.length > 1 ? row.fields[1] : '';
        final declaredRaw = row.fields.length > 2 ? row.fields[2] : '';
        if (!seen9900.add(target)) {
          issues.add(
            SpedIssue(
              line: row.lineNo,
              register: '9900',
              code: 'duplicate_register_count',
              message: 'duplicate 9900 count for register $target',
            ),
          );
        }
        final actual = counts[target] ?? 0;
        if (_parseCount(declaredRaw) != actual) {
          issues.add(
            SpedIssue(
              line: row.lineNo,
              register: '9900',
              code: 'register_count_mismatch',
              message:
                  'register $target count mismatch: '
                  'declared $declaredRaw, actual $actual',
            ),
          );
        }
      case final reg when reg.endsWith('990'):
        final blk = reg[0];
        final actual = blockCounts[blk] ?? 0;
        final declaredRaw = row.fields.length > 1 ? row.fields[1] : '';
        if (_parseCount(declaredRaw) != actual) {
          final code = reg == '9990'
              ? 'block9_count_mismatch'
              : 'block_count_mismatch';
          issues.add(
            SpedIssue(
              line: row.lineNo,
              register: reg,
              code: code,
              message:
                  'block $blk count mismatch: '
                  'declared $declaredRaw, actual $actual',
            ),
          );
        }
      case '9999':
        final declaredRaw = row.fields.length > 1 ? row.fields[1] : '';
        if (_parseCount(declaredRaw) != lineCount) {
          issues.add(
            SpedIssue(
              line: row.lineNo,
              register: '9999',
              code: 'line_count_mismatch',
              message:
                  'line count mismatch: '
                  'declared $declaredRaw, actual $lineCount',
            ),
          );
        }
    }
  }

  if (has9900) {
    final sortedRegs = counts.keys.toList()..sort();
    for (final reg in sortedRegs) {
      if (!seen9900.contains(reg)) {
        issues.add(
          SpedIssue(
            line: 0,
            register: reg,
            code: 'missing_register_count',
            message: 'missing 9900 count for register $reg',
          ),
        );
      }
    }
  }

  return SpedCheckResult(
    valid: issues.isEmpty,
    lineCount: lineCount,
    issues: issues,
  );
}
