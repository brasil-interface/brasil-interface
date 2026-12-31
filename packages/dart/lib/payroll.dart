/// Monthly employee INSS contribution, withheld IRRF income tax, and employer
/// FGTS deposit using dated official tables.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/payroll.dart' as payroll;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/payroll_tables.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// Input for [calculateInss].
final class InssInput {
  /// Creates an INSS calculation input.
  const new({required this.grossSalary, required this.month});

  /// Non-negative decimal gross salary with at most two decimal places.
  final String grossSalary;

  /// Reference month in `YYYY-MM` format.
  final String month;

  @override
  String toString() => 'InssInput(grossSalary: $grossSalary, month: $month)';
}

/// Result of [calculateInss].
final class InssResult {
  /// Creates an INSS calculation result.
  const new({
    required this.contribution,
    required this.contributionBase,
    required this.ceiling,
    required this.effectiveRate,
    required this.act,
  });

  /// Employee INSS contribution amount.
  final String contribution;

  /// Contribution base, capped at the period ceiling.
  final String contributionBase;

  /// Official INSS ceiling for the reference month.
  final String ceiling;

  /// Effective contribution rate as a percentage.
  final String effectiveRate;

  /// Official act defining the table used.
  final String act;

  @override
  String toString() =>
      'InssResult(contribution: $contribution, '
      'contributionBase: $contributionBase, ceiling: $ceiling, '
      'effectiveRate: $effectiveRate, act: $act)';
}

/// Input for [calculateIrpf].
final class IrpfInput {
  /// Creates an IRRF calculation input.
  const new({
    required this.grossSalary,
    required this.month,
    this.inss,
    this.dependents,
    this.alimony,
    this.otherDeductions,
  });

  /// Non-negative decimal gross salary with at most two decimal places.
  final String grossSalary;

  /// Reference month in `YYYY-MM` format.
  final String month;

  /// Optional INSS deduction; computed from [grossSalary] when omitted.
  final String? inss;

  /// Optional number of legal dependents (non-negative integer).
  final int? dependents;

  /// Optional court-ordered alimony deduction.
  final String? alimony;

  /// Optional other legal deductions.
  final String? otherDeductions;

  @override
  String toString() =>
      'IrpfInput(grossSalary: $grossSalary, month: $month, inss: $inss, '
      'dependents: $dependents, alimony: $alimony, '
      'otherDeductions: $otherDeductions)';
}

/// Result of [calculateIrpf].
final class IrpfResult {
  /// Creates an IRRF calculation result.
  const new({
    required this.tax,
    required this.taxBeforeReduction,
    required this.reduction,
    required this.taxableBase,
    required this.deductionUsed,
    required this.usedSimplified,
    required this.act,
  });

  /// Final withheld IRRF tax after the monthly reduction.
  final String tax;

  /// IRRF tax computed from the progressive table before reduction.
  final String taxBeforeReduction;

  /// Monthly reduction applied under Lei nº 15.270/2025.
  final String reduction;

  /// Taxable base after subtracting [deductionUsed].
  final String taxableBase;

  /// Larger of legal deductions and the simplified discount.
  final String deductionUsed;

  /// Whether the simplified discount was used instead of legal deductions.
  final bool usedSimplified;

  /// Official acts defining the table and reduction used.
  final String act;

  @override
  String toString() =>
      'IrpfResult(tax: $tax, taxBeforeReduction: $taxBeforeReduction, '
      'reduction: $reduction, taxableBase: $taxableBase, '
      'deductionUsed: $deductionUsed, usedSimplified: $usedSimplified, '
      'act: $act)';
}

/// Input for [calculateFgts].
final class FgtsInput {
  /// Creates an FGTS calculation input.
  const new({required this.grossSalary, this.category});

  /// Non-negative decimal gross salary with at most two decimal places.
  final String grossSalary;

  /// Worker category: `'standard'` (default) or `'apprentice'`.
  final String? category;

  @override
  String toString() =>
      'FgtsInput(grossSalary: $grossSalary, category: $category)';
}

/// Result of [calculateFgts].
final class FgtsResult {
  /// Creates an FGTS calculation result.
  const new({required this.deposit, required this.rate, required this.act});

  /// Monthly employer FGTS deposit amount.
  final String deposit;

  /// Applied FGTS rate as a percentage (`'8.00'` or `'2.00'`).
  final String rate;

  /// Legal act defining the FGTS rate.
  final String act;

  @override
  String toString() => 'FgtsResult(deposit: $deposit, rate: $rate, act: $act)';
}

/// Input for [calculateSalary].
final class SalaryInput {
  /// Creates a combined salary calculation input.
  const new({
    required this.grossSalary,
    required this.month,
    this.dependents,
    this.alimony,
    this.otherDeductions,
    this.fgtsCategory,
  });

  /// Non-negative decimal gross salary with at most two decimal places.
  final String grossSalary;

  /// Reference month in `YYYY-MM` format.
  final String month;

  /// Optional number of legal dependents (non-negative integer).
  final int? dependents;

  /// Optional court-ordered alimony deduction.
  final String? alimony;

  /// Optional other legal deductions.
  final String? otherDeductions;

  /// Optional FGTS worker category: `'standard'` (default) or `'apprentice'`.
  final String? fgtsCategory;

  @override
  String toString() =>
      'SalaryInput(grossSalary: $grossSalary, month: $month, '
      'dependents: $dependents, alimony: $alimony, '
      'otherDeductions: $otherDeductions, fgtsCategory: $fgtsCategory)';
}

/// Result of [calculateSalary].
final class SalaryResult {
  /// Creates a combined salary calculation result.
  const new({
    required this.grossSalary,
    required this.inss,
    required this.irpf,
    required this.netSalary,
    required this.fgts,
  });

  /// Normalized gross salary amount.
  final String grossSalary;

  /// Employee INSS contribution amount.
  final String inss;

  /// Withheld IRRF income tax amount.
  final String irpf;

  /// Net salary (`grossSalary - inss - irpf`).
  final String netSalary;

  /// Monthly employer FGTS deposit amount.
  final String fgts;

  @override
  String toString() =>
      'SalaryResult(grossSalary: $grossSalary, inss: $inss, irpf: $irpf, '
      'netSalary: $netSalary, fgts: $fgts)';
}

final RegExp _decimalRe = RegExp(r'^(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?$');
final RegExp _monthRe = RegExp(r'^[0-9]{4}-(0[1-9]|1[0-2])$');
final BigInt _hundred = BigInt.from(100);
final BigInt _tenThousand = BigInt.from(10000);
final BigInt _eight = BigInt.from(8);

BigInt _parseCents(String fn, String field, String value) {
  if (!_decimalRe.hasMatch(value)) {
    throw badArgument(
      fn,
      field,
      'payroll.R1',
      '$field must be a non-negative decimal with at most 2 decimal places',
    );
  }
  final parts = value.split('.');
  final fracPart = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  return BigInt.parse(parts[0]) * _hundred + BigInt.parse(fracPart);
}

String _formatCents(BigInt cents) {
  final abs = cents.abs();
  final intPart = abs ~/ _hundred;
  final fracPart = (abs % _hundred).toString().padLeft(2, '0');
  return '${cents.isNegative ? '-' : ''}$intPart.$fracPart';
}

BigInt _divHalfUp(BigInt num, BigInt den) => (num + den ~/ BigInt.two) ~/ den;

BigInt _min(BigInt a, BigInt b) => a < b ? a : b;

String _parseMonth(String fn, String value) {
  if (!_monthRe.hasMatch(value)) {
    throw badArgument(
      fn,
      'month',
      'payroll.R2',
      'month must be in YYYY-MM format',
    );
  }
  return value;
}

BigInt _parseDependents(String fn, int? value) {
  if (value == null) return BigInt.zero;
  if (value < 0) {
    throw badArgument(
      fn,
      'dependents',
      'payroll.R5',
      'dependents must be a non-negative integer',
    );
  }
  return BigInt.from(value);
}

BigInt _parseOptionalCents(String fn, String field, String? value) =>
    value == null ? BigInt.zero : _parseCents(fn, field, value);

String _parseCategory(String fn, String field, String? value) {
  final category = value ?? 'standard';
  if (category != 'standard' && category != 'apprentice') {
    throw badArgument(
      fn,
      field,
      'payroll.R6',
      "$field must be 'standard' or 'apprentice'",
    );
  }
  return category;
}

(BigInt, BigInt) _computeInssCents(BigInt grossCents, InssTable table) {
  final base = _min(grossCents, BigInt.from(table.ceiling));
  var total = BigInt.zero;
  for (final b in table.brackets) {
    final lo = BigInt.from(b.lo);
    if (base > lo) {
      final slice = _min(base, BigInt.from(b.hi)) - lo;
      // Truncated to 2 decimal places per bracket.
      total += (slice * BigInt.from(b.rateBps)) ~/ _tenThousand;
    }
  }
  return (total, base);
}

(IrpfResult, BigInt) _computeIrpf({
  required String fn,
  required BigInt gross,
  required String month,
  required BigInt? inssOverride,
  required BigInt dependents,
  required BigInt alimony,
  required BigInt otherDeductions,
}) {
  final inssCents =
      inssOverride ?? _computeInssCents(gross, findInssTable(fn, month)).$1;
  final table = findIrpfTable(fn, month);

  final legalDeductions =
      inssCents +
      dependents * BigInt.from(table.dependentDeduction) +
      alimony +
      otherDeductions;
  final simplifiedDiscount = BigInt.from(table.simplifiedDiscount);
  final usedSimplified = simplifiedDiscount > legalDeductions;
  final deductionUsed = usedSimplified ? simplifiedDiscount : legalDeductions;
  final taxableBase = gross > deductionUsed
      ? gross - deductionUsed
      : BigInt.zero;

  var taxBeforeReduction = BigInt.zero;
  for (final b in table.brackets) {
    final upTo = b.upTo;
    if (upTo == null || taxableBase <= BigInt.from(upTo)) {
      final raw =
          _divHalfUp(taxableBase * BigInt.from(b.rateBps), _tenThousand) -
          BigInt.from(b.parcel);
      taxBeforeReduction = raw > BigInt.zero ? raw : BigInt.zero;
      break;
    }
  }

  var reduction = BigInt.zero;
  if (gross <= BigInt.from(table.reductionZeroUpTo)) {
    reduction = _min(taxBeforeReduction, BigInt.from(table.reductionMax));
  } else if (gross <= BigInt.from(table.reductionFadeUpTo)) {
    final slopeDen = BigInt.from(table.reductionSlopeDen);
    final interceptScaled = BigInt.from(table.reductionIntercept) * slopeDen;
    final slopeScaled = gross * BigInt.from(table.reductionSlopeNum);
    final rawReduction = _divHalfUp(interceptScaled - slopeScaled, slopeDen);
    reduction = _min(taxBeforeReduction, rawReduction);
  }

  final tax = taxBeforeReduction - reduction;
  return (
    IrpfResult(
      tax: _formatCents(tax),
      taxBeforeReduction: _formatCents(taxBeforeReduction),
      reduction: _formatCents(reduction),
      taxableBase: _formatCents(taxableBase),
      deductionUsed: _formatCents(deductionUsed),
      usedSimplified: usedSimplified,
      act: table.act,
    ),
    tax,
  );
}

(FgtsResult, BigInt) _computeFgts(BigInt gross, String category) {
  final ratePct = category == 'apprentice' ? BigInt.two : _eight;
  // Truncated to 2 decimal places.
  final deposit = (gross * ratePct) ~/ _hundred;
  return (
    FgtsResult(
      deposit: _formatCents(deposit),
      rate: _formatCents(ratePct * _hundred),
      act: 'Lei nº 8.036/1990, art. 15',
    ),
    deposit,
  );
}

/// Computes the progressive employee INSS contribution for a reference month.
InssResult calculateInss(InssInput input) {
  const fn = 'payroll.calculateInss';
  final gross = _parseCents(fn, 'grossSalary', input.grossSalary);
  final month = _parseMonth(fn, input.month);
  final table = findInssTable(fn, month);
  final (contribution, base) = _computeInssCents(gross, table);
  final effectiveRate = gross == BigInt.zero
      ? BigInt.zero
      : _divHalfUp(contribution * _tenThousand, gross);
  return InssResult(
    contribution: _formatCents(contribution),
    contributionBase: _formatCents(base),
    ceiling: _formatCents(BigInt.from(table.ceiling)),
    effectiveRate: _formatCents(effectiveRate),
    act: table.act,
  );
}

/// Computes monthly withheld IRRF income tax, including automatic simplified
/// discount and the Lei nº 15.270/2025 reduction.
IrpfResult calculateIrpf(IrpfInput input) {
  const fn = 'payroll.calculateIrpf';
  final gross = _parseCents(fn, 'grossSalary', input.grossSalary);
  final month = _parseMonth(fn, input.month);
  final inssRaw = input.inss;
  final inssOverride = inssRaw == null
      ? null
      : _parseCents(fn, 'inss', inssRaw);
  final dependents = _parseDependents(fn, input.dependents);
  final alimony = _parseOptionalCents(fn, 'alimony', input.alimony);
  final other = _parseOptionalCents(
    fn,
    'otherDeductions',
    input.otherDeductions,
  );
  return _computeIrpf(
    fn: fn,
    gross: gross,
    month: month,
    inssOverride: inssOverride,
    dependents: dependents,
    alimony: alimony,
    otherDeductions: other,
  ).$1;
}

/// Computes the monthly employer FGTS deposit (8% standard or 2% apprentice).
FgtsResult calculateFgts(FgtsInput input) {
  const fn = 'payroll.calculateFgts';
  final gross = _parseCents(fn, 'grossSalary', input.grossSalary);
  final category = _parseCategory(fn, 'category', input.category);
  return _computeFgts(gross, category).$1;
}

/// Computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly
/// salary.
SalaryResult calculateSalary(SalaryInput input) {
  const fn = 'payroll.calculateSalary';
  final gross = _parseCents(fn, 'grossSalary', input.grossSalary);
  final month = _parseMonth(fn, input.month);
  final dependents = _parseDependents(fn, input.dependents);
  final alimony = _parseOptionalCents(fn, 'alimony', input.alimony);
  final other = _parseOptionalCents(
    fn,
    'otherDeductions',
    input.otherDeductions,
  );
  final category = _parseCategory(fn, 'fgtsCategory', input.fgtsCategory);
  final (inssCents, _) = _computeInssCents(gross, findInssTable(fn, month));
  final (_, irpfCents) = _computeIrpf(
    fn: fn,
    gross: gross,
    month: month,
    inssOverride: inssCents,
    dependents: dependents,
    alimony: alimony,
    otherDeductions: other,
  );
  final (_, fgtsCents) = _computeFgts(gross, category);
  return SalaryResult(
    grossSalary: _formatCents(gross),
    inss: _formatCents(inssCents),
    irpf: _formatCents(irpfCents),
    netSalary: _formatCents(gross - inssCents - irpfCents),
    fgts: _formatCents(fgtsCents),
  );
}
