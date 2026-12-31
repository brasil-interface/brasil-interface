// Official dated INSS and IRPF tables for `payroll.dart`.
import 'package:brasil_interface/src/errors.dart';

/// One progressive INSS contribution bracket.
final class InssBracket {
  /// Creates an INSS bracket in cents with `rateBps` = rate * 10000.
  const new({required this.lo, required this.hi, required this.rateBps});

  /// Lower bound (exclusive), in cents.
  final int lo;

  /// Upper bound (inclusive), in cents.
  final int hi;

  /// Rate scaled by 10000 (e.g. 7.5% = 750).
  final int rateBps;
}

/// One dated official INSS table.
final class InssTable {
  /// Creates an INSS table.
  const new({
    required this.validFrom,
    required this.validUntil,
    required this.act,
    required this.ceiling,
    required this.brackets,
  });

  /// First valid reference month (`YYYY-MM`).
  final String validFrom;

  /// Last valid reference month (`YYYY-MM`).
  final String validUntil;

  /// Official legal act citing this table.
  final String act;

  /// Contribution ceiling, in cents.
  final int ceiling;

  /// Progressive brackets in ascending order.
  final List<InssBracket> brackets;
}

/// One progressive IRRF bracket.
final class IrpfBracket {
  /// Creates an IRRF bracket with `upTo` and `parcel` in cents.
  const new({required this.upTo, required this.rateBps, required this.parcel});

  /// Upper bound (inclusive), in cents, or `null` for the top bracket.
  final int? upTo;

  /// Rate scaled by 10000 (e.g. 27.5% = 2750).
  final int rateBps;

  /// Deductible parcel, in cents.
  final int parcel;
}

/// One dated official IRRF table.
final class IrpfTable {
  /// Creates an IRRF table.
  const new({
    required this.validFrom,
    required this.validUntil,
    required this.act,
    required this.dependentDeduction,
    required this.simplifiedDiscount,
    required this.brackets,
    required this.reductionZeroUpTo,
    required this.reductionMax,
    required this.reductionFadeUpTo,
    required this.reductionIntercept,
    required this.reductionSlopeNum,
    required this.reductionSlopeDen,
  });

  /// First valid reference month (`YYYY-MM`).
  final String validFrom;

  /// Last valid reference month (`YYYY-MM`).
  final String validUntil;

  /// Official legal acts citing this table and reduction.
  final String act;

  /// Deduction per legal dependent, in cents.
  final int dependentDeduction;

  /// Monthly simplified discount, in cents.
  final int simplifiedDiscount;

  /// Progressive brackets in ascending order.
  final List<IrpfBracket> brackets;

  /// Gross salary up to which full reduction applies, in cents.
  final int reductionZeroUpTo;

  /// Maximum monthly reduction, in cents.
  final int reductionMax;

  /// Gross salary up to which linear fade reduction applies, in cents.
  final int reductionFadeUpTo;

  /// Linear reduction intercept, in cents.
  final int reductionIntercept;

  /// Linear reduction slope numerator (0.133145 = 133145 / 1_000_000).
  final int reductionSlopeNum;

  /// Linear reduction slope denominator.
  final int reductionSlopeDen;
}

/// Official INSS tables ordered by validity window.
const List<InssTable> inssTables = [
  InssTable(
    validFrom: '2026-01',
    validUntil: '2026-12',
    act: 'Portaria Interministerial MPS/MF nº 13/2026',
    ceiling: 847555,
    brackets: [
      InssBracket(lo: 0, hi: 162100, rateBps: 750),
      InssBracket(lo: 162100, hi: 290284, rateBps: 900),
      InssBracket(lo: 290284, hi: 435427, rateBps: 1200),
      InssBracket(lo: 435427, hi: 847555, rateBps: 1400),
    ],
  ),
];

/// Official IRRF tables ordered by validity window.
const List<IrpfTable> irpfTables = [
  IrpfTable(
    validFrom: '2026-01',
    validUntil: '2026-12',
    act: 'Lei nº 15.191/2025; Lei nº 15.270/2025',
    dependentDeduction: 18959,
    simplifiedDiscount: 60720,
    brackets: [
      IrpfBracket(upTo: 242880, rateBps: 0, parcel: 0),
      IrpfBracket(upTo: 282665, rateBps: 750, parcel: 18216),
      IrpfBracket(upTo: 375105, rateBps: 1500, parcel: 39416),
      IrpfBracket(upTo: 466468, rateBps: 2250, parcel: 67549),
      IrpfBracket(upTo: null, rateBps: 2750, parcel: 90873),
    ],
    reductionZeroUpTo: 500000,
    reductionMax: 31289,
    reductionFadeUpTo: 735000,
    reductionIntercept: 97862,
    reductionSlopeNum: 133145,
    reductionSlopeDen: 1000000,
  ),
];

/// Finds the official INSS table in force for [month], or throws `outOfRange`.
InssTable findInssTable(String fn, String month) {
  for (final table in inssTables) {
    if (month.compareTo(table.validFrom) >= 0 &&
        month.compareTo(table.validUntil) <= 0) {
      return table;
    }
  }
  throw BrasilInterfaceException(
    ErrorKind.outOfRange,
    fn,
    '$fn: no official INSS table for month $month',
    rule: 'payroll.R3',
  );
}

/// Finds the official IRRF table in force for [month], or throws `outOfRange`.
IrpfTable findIrpfTable(String fn, String month) {
  for (final table in irpfTables) {
    if (month.compareTo(table.validFrom) >= 0 &&
        month.compareTo(table.validUntil) <= 0) {
      return table;
    }
  }
  throw BrasilInterfaceException(
    ErrorKind.outOfRange,
    fn,
    '$fn: no official IRPF table for month $month',
    rule: 'payroll.R3',
  );
}
