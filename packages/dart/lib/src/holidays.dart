/// The holiday rows and the business days that `date` and `legal_deadline`
/// share. Internal: the public libraries wrap these.
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/generated/date_data.dart';
import 'package:brasil_interface/src/iso_date.dart';
import 'package:brasil_interface/src/uf.dart';

/// A holiday row of one scope: the rule, the scope, the validity dates and the
/// name.
typedef HolidayRow = (String, String, String?, String?, String?);

/// Easter Sunday of [year], as a day (date.R11, Meeus, Jones and Butcher).
int easter(int year) {
  final a = year % 19;
  final b = year ~/ 100;
  final c = year % 100;
  final g = (b - (b + 8) ~/ 25 + 1) ~/ 3;
  final h = (19 * a + b - b ~/ 4 - g + 15) % 30;
  final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - (c % 4)) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final n = h + l - 7 * m + 114;
  return dayFrom(year, n ~/ 31, n % 31 + 1);
}

/// The day a holiday rule gives in [year]: `MM-DD`, `easter+n`, `easter-n`, or
/// `date.R13` for SC (25 November moves to the next Sunday on a weekday).
int _dayOfRule(String rule, int year) {
  if (rule.startsWith('easter')) {
    return easter(year) + int.parse(rule.substring('easter'.length));
  }
  if (rule == 'date.R13') {
    final day = dayFrom(year, 11, 25);
    final w = weekday(day);
    return w == 0 || w == 6 ? day : day + 7 - w;
  }
  return dayFrom(
    year,
    int.parse(rule.substring(0, 2)),
    int.parse(rule.substring(3)),
  );
}

/// The ISO date of a holiday row in [year], or null when its law is not in
/// force on that date (date.R5, R14).
String? dateOf(String rule, String? validFrom, String? validUntil, int year) {
  final date = isoDate(_dayOfRule(rule, year));
  final from = validFrom ?? date;
  final until = validUntil ?? date;
  return from.compareTo(date) <= 0 && date.compareTo(until) <= 0 ? date : null;
}

/// The holiday rows of [uf] (or national only when null). Throws `unsupported`
/// with [rule] when a row of that scope is on hold.
List<HolidayRow> rowsFor(String fn, String? uf, [String rule = 'date.R7']) {
  final scope = uf == null ? 'BR' : ufOf(fn, uf);
  final rows = <HolidayRow>[];
  var onHold = false;
  for (final (rowUf, holidayRule, from, until, answer, name) in dateHolidays) {
    if (rowUf != 'BR' && rowUf != scope) continue;
    if (answer == 'unsupported') onHold = true;
    if (answer == 'holiday') rows.add((holidayRule, rowUf, from, until, name));
  }
  if (onHold) {
    throw BrasilInterfaceException(
      ErrorKind.unsupported,
      fn,
      '$fn: the holidays of $scope are on hold',
      rule: rule,
    );
  }
  return rows;
}

/// The business-day test of one scope (date.R17): Monday to Friday, and not a
/// holiday of [rows], nor a day that [closed] gives for the year. A year's
/// holidays are read once, when a walk first reaches that year (DEC-261).
bool Function(int) businessDays(
  List<HolidayRow> rows, [
  Iterable<int> Function(int year)? closed,
]) {
  final years = <int, Set<int>>{};
  return (int day) {
    final w = weekday(day);
    if (w == 0 || w == 6) return false;
    final year = int.parse(isoDate(day).substring(0, 4));
    final holidays = years.putIfAbsent(year, () {
      return {
        for (final r in rows)
          if (dateOf(r.$1, r.$3, r.$4, year) case final d?) dayOf(d),
        ...?closed?.call(year),
      };
    });
    return !holidays.contains(day);
  };
}
