/// Legal deadlines: the day a deadline in days falls due. Business days under
/// the CPC and the CLT, calendar days under the CPP and Lei 9.784/1999
/// (legalDeadline.R1 to R14). Dates are ISO strings (`YYYY-MM-DD`, C-SIG-10).
///
/// Import with a prefix:
/// `import 'package:brasil_interface/legal_deadline.dart' as legal_deadline;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/holidays.dart';
import 'package:brasil_interface/src/iso_date.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

final int _last = dayOf('9999-12-31');

/// The days of [year] that close every court (R5) and, with [federal], the
/// federal and superior courts (R6).
Iterable<int> _courtHolidays(int year, bool federal) {
  final sunday = easter(year);
  return [
    sunday - 47,
    dayFrom(year, 12, 8),
    if (federal) ...[
      sunday - 48,
      dayFrom(year, 8, 11),
      dayFrom(year, 11, 1),
      dayFrom(year, 11, 2),
      for (var n = 4; n >= 0; n--) sunday - n,
      for (var d = 1; d <= 6; d++) dayFrom(year, 1, d),
      for (var d = 20; d <= 31; d++) dayFrom(year, 12, d),
    ],
  ];
}

/// The business days of the options (R5, R6, R9), before `closedDays`.
bool Function(int) _courtCalendar(String fn, String? uf, bool federal) =>
    businessDays(
      rowsFor(fn, uf, 'legalDeadline.R9'),
      (year) => _courtHolidays(year, federal),
    );

/// Whether [day] is outside 20 December to 20 January (R8).
bool _outsideRecess(int day) {
  final monthDay = isoDate(day).substring(5);
  return monthDay.compareTo('01-20') > 0 && monthDay.compareTo('12-20') < 0;
}

/// The start day and the closed days, checked in the order of C-SIG-12: `days`
/// (R2), `closedDays` (R3), then `date` (R1). The caller's list is not changed.
(int, Set<int>) _read(
  String fn,
  String date,
  int days,
  List<String> closedDays,
) {
  if (days < 1) {
    throw badArgument(
      fn,
      'days',
      'legalDeadline.R2',
      'days must be a whole number, 1 or more',
    );
  }
  final closed = <int>{};
  for (final item in closedDays) {
    final day = parseDay(item);
    if (day == null) {
      throw badArgument(
        fn,
        'closedDays',
        'legalDeadline.R3',
        'closedDays must be a list of dates',
      );
    }
    closed.add(day);
  }
  final start = parseDay(date);
  if (start == null) {
    throw BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: the date is not a real day',
      rule: 'legalDeadline.R1',
    );
  }
  return (start, closed);
}

/// The n-th day after [from] that [counts], or [from] when [n] is 0. It stops
/// with `out_of_range` (R14) as soon as more days are needed than are left up
/// to 9999-12-31, so a huge [n] answers at once.
int _nth(String fn, int from, int n, bool Function(int) counts) {
  var day = from;
  var left = n;
  while (left > 0) {
    day += 1;
    if (left > _last - day + 1) {
      throw BrasilInterfaceException(
        ErrorKind.outOfRange,
        fn,
        '$fn: the due day is after 9999-12-31',
        rule: 'legalDeadline.R14',
      );
    }
    if (counts(day)) left -= 1;
  }
  return day;
}

/// The due day of a deadline in business days, under the CPC and the CLT
/// (legalDeadline.R7). The start day [date] is never counted, and 20 December
/// to 20 January suspends the count. [closedDays] lists the days without court
/// hours that federal and state law do not set, such as municipal holidays,
/// optional days off and suspensions by a court act. Pass `[]` for none.
///
/// Throws [BrasilInterfaceException]: `invalid_input` for a bad [date],
/// `invalid_argument` for a bad [days], [closedDays] or [uf], `unsupported` for
/// a UF whose holidays are on hold, `out_of_range` past 9999-12-31.
String getCivilDueDate(
  String date,
  int days,
  List<String> closedDays, {
  String? uf,
  bool federalCourt = false,
}) {
  const fn = 'legalDeadline.getCivilDueDate';
  final calendar = _courtCalendar(fn, uf, federalCourt);
  final (start, closed) = _read(fn, date, days, closedDays);
  bool open(int day) =>
      _outsideRecess(day) && calendar(day) && !closed.contains(day);
  return isoDate(_nth(fn, start, days, open));
}

/// The due day in calendar days under the CPP (legalDeadline.R10 and R11), with
/// or without the 20 December to 20 January recess. [fn] names the function in
/// its errors.
String _criminalDue(
  String fn,
  String date,
  int days,
  List<String> closedDays,
  String? uf,
  bool federalCourt,
  bool recess,
) {
  final calendar = _courtCalendar(fn, uf, federalCourt);
  final (start, closed) = _read(fn, date, days, closedDays);
  bool counts(int day) => !recess || _outsideRecess(day);
  bool open(int day) => counts(day) && calendar(day) && !closed.contains(day);
  final last = _nth(fn, _nth(fn, start, 1, open), days - 1, counts);
  return isoDate(_nth(fn, last - 1, 1, open));
}

/// The due day of a deadline in calendar days, under the CPP (legalDeadline.R10
/// and R11). It starts on the first day with court hours after [date], and a
/// due day without court hours moves to the next one that has them. 20 December
/// to 20 January suspends the count. [closedDays] and the errors are those of
/// [getCivilDueDate].
String getCriminalDueDate(
  String date,
  int days,
  List<String> closedDays, {
  String? uf,
  bool federalCourt = false,
}) => _criminalDue(
  'legalDeadline.getCriminalDueDate',
  date,
  days,
  closedDays,
  uf,
  federalCourt,
  true,
);

/// The due day of a deadline in calendar days for the exceptions of CPP art.
/// 798-A (a defendant in custody, Lei Maria da Penha, urgent measures). It is
/// [getCriminalDueDate] without the 20 December to 20 January suspension
/// (legalDeadline.R8). [closedDays] and the errors are those of
/// [getCivilDueDate].
String getUrgentCriminalDueDate(
  String date,
  int days,
  List<String> closedDays, {
  String? uf,
  bool federalCourt = false,
}) => _criminalDue(
  'legalDeadline.getUrgentCriminalDueDate',
  date,
  days,
  closedDays,
  uf,
  federalCourt,
  false,
);

/// The due day of a deadline in calendar days, under Lei 9.784/1999, the
/// federal administrative procedure (legalDeadline.R12). Nothing suspends it,
/// and a due day that is not a business day moves to the next one. [closedDays]
/// and the errors are those of [getCivilDueDate].
String getAdministrativeDueDate(
  String date,
  int days,
  List<String> closedDays, {
  String? uf,
}) {
  const fn = 'legalDeadline.getAdministrativeDueDate';
  final calendar = businessDays(rowsFor(fn, uf, 'legalDeadline.R9'));
  final (start, closed) = _read(fn, date, days, closedDays);
  final last = _nth(fn, start, days, (_) => true);
  return isoDate(
    _nth(fn, last - 1, 1, (day) => calendar(day) && !closed.contains(day)),
  );
}
