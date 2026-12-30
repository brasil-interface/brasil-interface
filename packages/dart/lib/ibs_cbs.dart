/// Regular-regime CBS and IBS calculation per LC 214/2025 with HALF_EVEN
/// rounding (`ibsCbs.R1` to `ibsCbs.R3`).
///
/// Import with a prefix:
/// `import 'package:brasil_interface/ibs_cbs.dart' as ibs_cbs;`
library;

import 'package:brasil_interface/src/errors.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

const int _scale = 1000000;
final BigInt _scaleBig = BigInt.from(_scale);
final BigInt _two = BigInt.from(2);

/// Input fields for [calculate] (`ibsCbs.R1`).
final class IbsCbsInput {
  /// Creates calculation input fields.
  const new({
    required this.baseCents,
    required this.cbsRate,
    required this.ibsUfRate,
    required this.ibsMunRate,
    required this.reductionRate,
  });

  /// Tax base in cents (`>= 0`).
  final int baseCents;

  /// Nominal CBS rate in 1/10000 of a percent (`0..1000000`).
  final int cbsRate;

  /// Nominal state IBS (UF) rate in 1/10000 of a percent (`0..1000000`).
  final int ibsUfRate;

  /// Nominal municipal IBS rate in 1/10000 of a percent (`0..1000000`).
  final int ibsMunRate;

  /// Reduction rate in 1/10000 of a percent (`0..1000000`).
  final int reductionRate;
}

/// Result of [calculate] (`ibsCbs.R3`).
final class IbsCbsResult {
  /// Creates a calculation result in cents.
  const new({
    required this.cbsCents,
    required this.ibsUfCents,
    required this.ibsMunCents,
    required this.ibsTotalCents,
    required this.totalCents,
  });

  /// CBS amount in cents.
  final int cbsCents;

  /// State IBS (UF) amount in cents.
  final int ibsUfCents;

  /// Municipal IBS amount in cents.
  final int ibsMunCents;

  /// Sum of [ibsUfCents] and [ibsMunCents].
  final int ibsTotalCents;

  /// Sum of [cbsCents] and [ibsTotalCents].
  final int totalCents;
}

bool _isValidRate(int value) => value >= 0 && value <= _scale;

int _mulDivHalfEven(int a, int b) {
  final product = BigInt.from(a) * BigInt.from(b);
  var q = product ~/ _scaleBig;
  final r = product.remainder(_scaleBig);
  final twice = r * _two;
  if (twice > _scaleBig || (twice == _scaleBig && q.isOdd)) {
    q += BigInt.one;
  }
  return q.toInt();
}

/// Computes the effective rate after reduction in 1/10000 of a percent with
/// HALF_EVEN rounding (`ibsCbs.R1`, `ibsCbs.R2`).
int effectiveRate(int nominalRate, int reductionRate) {
  if (!_isValidRate(nominalRate) || !_isValidRate(reductionRate)) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      'ibsCbs.effectiveRate',
      'rates must be integers between 0 and 1000000',
      rule: 'ibsCbs.R1',
    );
  }
  return _mulDivHalfEven(nominalRate, _scale - reductionRate);
}

/// Computes regular-regime CBS and IBS (UF + Municipal) amounts in cents with
/// HALF_EVEN rounding (`ibsCbs.R1` to `ibsCbs.R3`).
IbsCbsResult calculate(IbsCbsInput fields) {
  if (fields.baseCents < 0 ||
      !_isValidRate(fields.cbsRate) ||
      !_isValidRate(fields.ibsUfRate) ||
      !_isValidRate(fields.ibsMunRate) ||
      !_isValidRate(fields.reductionRate)) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      'ibsCbs.calculate',
      'baseCents must be >= 0 and rates must be integers between 0 and 1000000',
      rule: 'ibsCbs.R1',
    );
  }
  final cbsEff = effectiveRate(fields.cbsRate, fields.reductionRate);
  final ibsUfEff = effectiveRate(fields.ibsUfRate, fields.reductionRate);
  final ibsMunEff = effectiveRate(fields.ibsMunRate, fields.reductionRate);

  final cbsCents = _mulDivHalfEven(fields.baseCents, cbsEff);
  final ibsUfCents = _mulDivHalfEven(fields.baseCents, ibsUfEff);
  final ibsMunCents = _mulDivHalfEven(fields.baseCents, ibsMunEff);
  final ibsTotalCents = ibsUfCents + ibsMunCents;
  final totalCents = cbsCents + ibsTotalCents;

  return IbsCbsResult(
    cbsCents: cbsCents,
    ibsUfCents: ibsUfCents,
    ibsMunCents: ibsMunCents,
    ibsTotalCents: ibsTotalCents,
    totalCents: totalCents,
  );
}
