/// Termination pay: itemized CLT termination pay components for four settled
/// contract endings. Calculation aid only, not legal advice.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/termination.dart' as termination;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/iso_date.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// Input for [calculate].
final class TerminationInput {
  /// Creates the input for one termination calculation.
  const new({
    required this.grossSalary,
    required this.admissionDate,
    required this.terminationDate,
    required this.terminationType,
    required this.noticeMode,
    this.expiredVacationPeriods,
    this.fgtsBalance,
  });

  /// Monthly gross salary as a non-negative decimal string (up to 2 places).
  final String grossSalary;

  /// Admission ISO date (`YYYY-MM-DD`).
  final String admissionDate;

  /// Termination ISO date (`YYYY-MM-DD`), on or after [admissionDate].
  final String terminationDate;

  /// One of `dismissal_without_cause`, `dismissal_for_cause`, `resignation`,
  /// or `mutual_agreement`.
  final String terminationType;

  /// One of `worked`, `indemnified`, or `waived`.
  final String noticeMode;

  /// Number of expired (accrued, untaken) vacation periods, when any.
  final int? expiredVacationPeriods;

  /// Current FGTS balance as a non-negative decimal string, when given.
  final String? fgtsBalance;

  @override
  String toString() =>
      'TerminationInput(grossSalary: $grossSalary, '
      'admissionDate: $admissionDate, terminationDate: $terminationDate, '
      'terminationType: $terminationType, noticeMode: $noticeMode, '
      'expiredVacationPeriods: $expiredVacationPeriods, '
      'fgtsBalance: $fgtsBalance)';
}

/// Itemized result of [calculate] (calculation aid only, not legal advice).
final class TerminationResult {
  /// Creates one itemized termination result.
  const new({
    required this.salaryBalance,
    required this.noticeDays,
    required this.noticePay,
    required this.thirteenthProportional,
    required this.proportionalVacation,
    required this.proportionalVacationThird,
    required this.expiredVacation,
    required this.expiredVacationThird,
    required this.totalGross,
    required this.fgtsFine,
  });

  /// Salary balance for days worked in the termination month.
  final String salaryBalance;

  /// Statutory notice period in days.
  final int noticeDays;

  /// Indemnified notice pay amount.
  final String noticePay;

  /// Proportional 13th salary.
  final String thirteenthProportional;

  /// Proportional vacation pay.
  final String proportionalVacation;

  /// Constitutional 1/3 on proportional vacation pay.
  final String proportionalVacationThird;

  /// Expired vacation pay.
  final String expiredVacation;

  /// Constitutional 1/3 on expired vacation pay.
  final String expiredVacationThird;

  /// Sum of all gross termination pay components (excluding [fgtsFine]).
  final String totalGross;

  /// FGTS termination fine (40% or 20%, or `0.00`).
  final String fgtsFine;

  @override
  String toString() =>
      'TerminationResult(salaryBalance: $salaryBalance, '
      'noticeDays: $noticeDays, noticePay: $noticePay, '
      'thirteenthProportional: $thirteenthProportional, '
      'proportionalVacation: $proportionalVacation, '
      'proportionalVacationThird: $proportionalVacationThird, '
      'expiredVacation: $expiredVacation, '
      'expiredVacationThird: $expiredVacationThird, '
      'totalGross: $totalGross, fgtsFine: $fgtsFine)';
}

const int _dayMs = 86400000;
final RegExp _decimalRe = RegExp(r'^(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?$');
const Set<String> _terminationTypes = {
  'dismissal_without_cause',
  'dismissal_for_cause',
  'resignation',
  'mutual_agreement',
};
const Set<String> _noticeModes = {'worked', 'indemnified', 'waived'};

final BigInt _three = BigInt.from(3);
final BigInt _twelve = BigInt.from(12);
final BigInt _twenty = BigInt.from(20);
final BigInt _thirty = BigInt.from(30);
final BigInt _forty = BigInt.from(40);
final BigInt _sixty = BigInt.from(60);
final BigInt _hundred = BigInt.from(100);

typedef _Ymd = ({int day, int y, int m, int d});

int _daysInMonth(int y, int m) {
  if (m == 2) {
    final leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    return leap ? 29 : 28;
  }
  return m == 4 || m == 6 || m == 9 || m == 11 ? 30 : 31;
}

_Ymd _parseDate(String fn, String field, String value) {
  final day = parseDay(value);
  if (day == null) {
    throw badArgument(
      fn,
      field,
      'termination.R1',
      '$field must be a valid ISO date YYYY-MM-DD',
    );
  }
  return (
    day: day,
    y: int.parse(value.substring(0, 4)),
    m: int.parse(value.substring(5, 7)),
    d: int.parse(value.substring(8, 10)),
  );
}

_Ymd _fromDay(int day) {
  final dt = DateTime.fromMillisecondsSinceEpoch(day * _dayMs, isUtc: true);
  return (day: day, y: dt.year, m: dt.month, d: dt.day);
}

int _completedYears(_Ymd adm, _Ymd end) {
  var y = end.y - adm.y;
  if (end.m < adm.m || (end.m == adm.m && end.d < adm.d)) {
    y -= 1;
  }
  return y < 0 ? 0 : y;
}

_Ymd _addYearsClamped(_Ymd dt, int years) {
  final y = dt.y + years;
  final maxD = _daysInMonth(y, dt.m);
  final d = dt.d > maxD ? maxD : dt.d;
  return (day: dayFrom(y, dt.m, d), y: y, m: dt.m, d: d);
}

BigInt _parseCents(String fn, String field, String value) {
  if (!_decimalRe.hasMatch(value)) {
    throw badArgument(
      fn,
      field,
      'termination.R1',
      '$field must be a non-negative decimal with at most 2 decimal places',
    );
  }
  final dot = value.indexOf('.');
  final intPart = dot < 0 ? value : value.substring(0, dot);
  final fracPart = dot < 0 ? '' : value.substring(dot + 1);
  return BigInt.parse(intPart) * _hundred +
      BigInt.parse(fracPart.padRight(2, '0'));
}

String _formatCents(BigInt cents) {
  final intPart = cents ~/ _hundred;
  final fracPart = (cents % _hundred).toString().padLeft(2, '0');
  return '$intPart.$fracPart';
}

BigInt _divHalfUp(BigInt num, BigInt den) => (num + den ~/ BigInt.two) ~/ den;

/// Computes itemized CLT termination pay components (calculation aid only,
/// not legal advice).
TerminationResult calculate(TerminationInput fields) {
  const fn = 'termination.calculate';

  final gross = _parseCents(fn, 'grossSalary', fields.grossSalary);
  final adm = _parseDate(fn, 'admissionDate', fields.admissionDate);
  final term = _parseDate(fn, 'terminationDate', fields.terminationDate);
  if (term.day < adm.day) {
    throw badArgument(
      fn,
      'terminationDate',
      'termination.R1',
      'terminationDate must be on or after admissionDate',
    );
  }

  final ttype = fields.terminationType;
  if (!_terminationTypes.contains(ttype)) {
    throw badArgument(
      fn,
      'terminationType',
      'termination.R2',
      'invalid terminationType',
    );
  }
  final noticeMode = fields.noticeMode;
  if (!_noticeModes.contains(noticeMode)) {
    throw badArgument(fn, 'noticeMode', 'termination.R2', 'invalid noticeMode');
  }

  final expRaw = fields.expiredVacationPeriods ?? 0;
  if (expRaw < 0) {
    throw badArgument(
      fn,
      'expiredVacationPeriods',
      'termination.R1',
      'expiredVacationPeriods must be a non-negative integer',
    );
  }
  final expVacPeriods = BigInt.from(expRaw);
  final fgtsRaw = fields.fgtsBalance;
  final fgtsBalance = fgtsRaw == null
      ? BigInt.zero
      : _parseCents(fn, 'fgtsBalance', fgtsRaw);

  final sameMonth = adm.y == term.y && adm.m == term.m;
  final int daysWorked;
  if (term.d == _daysInMonth(term.y, term.m) && (!sameMonth || adm.d == 1)) {
    daysWorked = 30;
  } else {
    final rawDays = sameMonth ? term.d - adm.d + 1 : term.d;
    daysWorked = rawDays > 30 ? 30 : rawDays;
  }
  final salaryBalance = _divHalfUp(gross * BigInt.from(daysWorked), _thirty);

  final yrs = _completedYears(adm, term);
  var noticeDays = 0;
  if (ttype == 'dismissal_without_cause' || ttype == 'mutual_agreement') {
    final raw = 30 + 3 * yrs;
    noticeDays = raw > 90 ? 90 : raw;
  } else if (ttype == 'resignation') {
    noticeDays = 30;
  }

  var noticePay = BigInt.zero;
  var effEnd = term;
  if (noticeMode == 'indemnified' && ttype == 'dismissal_without_cause') {
    noticePay = _divHalfUp(gross * BigInt.from(noticeDays), _thirty);
    effEnd = _fromDay(term.day + noticeDays);
  } else if (noticeMode == 'indemnified' && ttype == 'mutual_agreement') {
    noticePay = _divHalfUp(gross * BigInt.from(noticeDays), _sixty);
    effEnd = _fromDay(term.day + noticeDays);
  }

  var thirteenth = BigInt.zero;
  var propVac = BigInt.zero;
  if (ttype != 'dismissal_for_cause') {
    final jan1Day = dayFrom(term.y, 1, 1);
    final start13 = adm.day > jan1Day
        ? adm
        : (day: jan1Day, y: term.y, m: 1, d: 1);
    var avos13 = 0;
    var cy = start13.y;
    var cm = start13.m;
    while (cy < effEnd.y || (cy == effEnd.y && cm <= effEnd.m)) {
      final mStart = cy == start13.y && cm == start13.m
          ? start13.day
          : dayFrom(cy, cm, 1);
      final mEnd = cy == effEnd.y && cm == effEnd.m
          ? effEnd.day
          : dayFrom(cy, cm, _daysInMonth(cy, cm));
      if (mEnd - mStart + 1 >= 15) {
        avos13 += 1;
      }
      cm += 1;
      if (cm > 12) {
        cm = 1;
        cy += 1;
      }
    }
    thirteenth = _divHalfUp(gross * BigInt.from(avos13), _twelve);

    final effYrs = _completedYears(adm, effEnd);
    final anniv = _addYearsClamped(adm, effYrs);
    var months = (effEnd.y - anniv.y) * 12 + (effEnd.m - anniv.m);
    if (effEnd.d < anniv.d) {
      months -= 1;
    }
    final totalMonths = anniv.m - 1 + months;
    final ny = anniv.y + totalMonths ~/ 12;
    final nm = (totalMonths % 12) + 1;
    final maxD = _daysInMonth(ny, nm);
    final nd = anniv.d > maxD ? maxD : anniv.d;
    final remDays = effEnd.day - dayFrom(ny, nm, nd) + 1;
    final avosVac = months + (remDays >= 15 ? 1 : 0) + (effYrs - yrs) * 12;
    propVac = _divHalfUp(gross * BigInt.from(avosVac), _twelve);
  }

  final propVacThird = _divHalfUp(propVac, _three);
  final expVac = gross * expVacPeriods;
  final expVacThird = _divHalfUp(expVac, _three);
  final totalGross =
      salaryBalance +
      noticePay +
      thirteenth +
      propVac +
      propVacThird +
      expVac +
      expVacThird;

  var fgtsFine = BigInt.zero;
  if (ttype == 'dismissal_without_cause') {
    fgtsFine = _divHalfUp(fgtsBalance * _forty, _hundred);
  } else if (ttype == 'mutual_agreement') {
    fgtsFine = _divHalfUp(fgtsBalance * _twenty, _hundred);
  }

  return TerminationResult(
    salaryBalance: _formatCents(salaryBalance),
    noticeDays: noticeDays,
    noticePay: _formatCents(noticePay),
    thirteenthProportional: _formatCents(thirteenth),
    proportionalVacation: _formatCents(propVac),
    proportionalVacationThird: _formatCents(propVacThird),
    expiredVacation: _formatCents(expVac),
    expiredVacationThird: _formatCents(expVacThird),
    totalGross: _formatCents(totalGross),
    fgtsFine: _formatCents(fgtsFine),
  );
}
