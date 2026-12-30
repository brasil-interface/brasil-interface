/// Date: the national and UF holidays of a date or a year. Dates are ISO
/// strings (`YYYY-MM-DD`, C-SIG-10); a holiday row is in force between its
/// validity dates.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/date.dart' as date;`
library;

import 'package:brasil_interface/number.dart' as number;
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/holidays.dart';
import 'package:brasil_interface/src/iso_date.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// One holiday on one day, in one scope (`BR` or a UF).
final class Holiday {
  /// Creates one holiday.
  const new({required this.date, required this.name, required this.scope});

  /// The ISO date of the holiday.
  final String date;

  /// The name of the holiday, as the law gives it.
  final String name;

  /// `BR` for national holidays, else the UF.
  final String scope;

  @override
  String toString() => 'Holiday(date: $date, name: $name, scope: $scope)';
}

/// Whether [value] is a holiday in [uf] (national when null). `false` for a
/// bad date (C-SIG-1). Throws `invalid_argument` or `unsupported` for [uf].
bool isHoliday(String value, {String? uf}) {
  final rows = rowsFor('date.isHoliday', uf);
  final day = parseDay(value);
  if (day == null) return false;
  final year = int.parse(value.substring(0, 4));
  final iso = isoDate(day);
  return rows.any((r) => dateOf(r.$1, r.$3, r.$4, year) == iso);
}

/// The holidays of [year] in [uf] (national when null), sorted by date, then
/// scope, then name (R15). Throws `invalid_argument` for a year outside 1 to
/// 9999.
List<Holiday> getHolidays(int year, {String? uf}) {
  const fn = 'date.getHolidays';
  final rows = rowsFor(fn, uf);
  if (year < 1 || year > 9999) {
    throw badArgument(fn, 'year', 'date.R16', 'year must be 1 to 9999');
  }
  final found = <Holiday>[];
  for (final (rule, scope, from, until, name) in rows) {
    final date = dateOf(rule, from, until, year);
    if (date != null) {
      found.add(Holiday(date: date, name: name!, scope: scope));
    }
  }
  found.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    final byScope = a.scope.compareTo(b.scope);
    return byScope != 0 ? byScope : a.name.compareTo(b.name);
  });
  return found;
}

/// The business-day test of one scope (date.R17). Options are read here, so
/// [fn] and [uf] must be checked before any argument. A year's holidays are
/// read once, when a walk first reaches that year (DEC-261).
bool Function(int) _businessDays(String fn, String? uf) =>
    businessDays(rowsFor(fn, uf));

BrasilInterfaceException _outOfRange(String fn, String rule) =>
    BrasilInterfaceException(
      ErrorKind.outOfRange,
      fn,
      '$fn: the result is outside 0001-01-01 to 9999-12-31',
      rule: rule,
    );

/// Walks [n] business days from [date], forward for [step] 1 and back for -1
/// (date.R18, date.R19). Options are read first, then n, then the date
/// (C-SIG-12).
String _walk(String fn, String date, int n, String? uf, int step) {
  final rule = step > 0 ? 'date.R18' : 'date.R19';
  final business = _businessDays(fn, uf);
  if (n < 0) {
    throw badArgument(fn, 'n', rule, 'n must be a whole number, 0 or more');
  }
  final day = parseDay(date);
  if (day == null) {
    throw BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: the date is not a real day',
      rule: 'date.R2',
    );
  }
  // Each business day is at least one day away, so more days than are left can
  // never be reached (DEC-261).
  final room = step > 0 ? dayFrom(9999, 12, 31) - day : day - dayFrom(1, 1, 1);
  if (n > room) throw _outOfRange(fn, rule);
  var cur = day;
  var found = 0;
  while (found < n) {
    cur += step;
    if (!inRange(cur)) throw _outOfRange(fn, rule);
    if (business(cur)) found++;
  }
  return isoDate(cur);
}

/// Whether [value] is a business day: Monday to Friday, and not a holiday of
/// the scope (date.R17). `false` for a value that is not a real date (DEC-260).
/// Throws for [uf] as [isHoliday] does.
bool isBusinessDay(String value, {String? uf}) {
  final business = _businessDays('date.isBusinessDay', uf);
  final day = parseDay(value);
  return day != null && business(day);
}

/// The n-th business day after [date]. With n = 0 it returns [date] (date.R18).
String addBusinessDays(String date, int n, {String? uf}) =>
    _walk('date.addBusinessDays', date, n, uf, 1);

/// The n-th business day before [date]. With n = 0 it returns [date]
/// (date.R19).
String subBusinessDays(String date, int n, {String? uf}) =>
    _walk('date.subBusinessDays', date, n, uf, -1);

/// The business days d with [startDate] < d <= [endDate]. Negative when
/// [endDate] is before [startDate] (date.R20).
int differenceInBusinessDays(String startDate, String endDate, {String? uf}) {
  const fn = 'date.differenceInBusinessDays';
  final business = _businessDays(fn, uf);
  final start = parseDay(startDate);
  final end = parseDay(endDate);
  if (start == null || end == null) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      'date.differenceInBusinessDays: a date is not a real day',
      rule: 'date.R2',
    );
  }
  final forward = start <= end;
  final lo = forward ? start : end;
  final hi = forward ? end : start;
  var count = 0;
  for (var day = lo + 1; day <= hi; day++) {
    if (business(day)) count++;
  }
  return forward ? count : -count;
}

const _months = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];

/// The date in words, in lower case: 2024-03-02 is
/// "dois de março de dois mil e vinte e quatro" (date.R22).
///
/// Throws `invalid_input` for a value that is not an existing ISO date
/// (date.R21).
String convertToWords(String value) {
  const fn = 'date.convertToWords';
  if (parseDay(value) == null) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: value is not an ISO date',
      rule: 'date.R21',
    );
  }
  final day = int.parse(value.substring(8)) == 1
      ? 'primeiro'
      : number.convertToWords(value.substring(8));
  final month = _months[int.parse(value.substring(5, 7)) - 1];
  return '$day de $month de ${number.convertToWords(value.substring(0, 4))}';
}
