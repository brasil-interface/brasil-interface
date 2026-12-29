# Copyright 2023-2026 Pietro Bondioli
"""Due days of legal deadlines in days (legalDeadline.R1 to R14). Dates are ISO."""

from collections.abc import Callable, Sequence
from typing import NamedTuple

from brasil_interface._holidays import Calendar, day_in, easter, rows_for
from brasil_interface._isodate import LAST, iso_date, parse_day
from brasil_interface._options import check_bool
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument


def _court_holidays(year: int, *, federal: bool) -> list[int]:
    """Return the days that close every court (R5) and, with `federal`, the federal ones (R6)."""
    sunday = easter(year)
    days = [sunday - 47, day_in(year, 12, 8)]
    if federal:
        days += [sunday - 48, day_in(year, 8, 11), day_in(year, 11, 1), day_in(year, 11, 2)]
        days += [sunday - n for n in (4, 3, 2, 1, 0)]
        days += [day_in(year, 1, d) for d in range(1, 7)]
        days += [day_in(year, 12, d) for d in range(20, 32)]
    return days


class _Count(NamedTuple):
    """The court business days of the options, and whether the 20 December recess stops a count."""

    calendar: Calendar
    recess: bool


def _outside_recess(day: int) -> bool:
    """Return whether a day is outside 20 December to 20 January (R8)."""
    month_day = iso_date(day)[5:]
    return "01-20" < month_day < "12-20"


def _court_calendar(fn: str, uf: str | None, federal: object) -> Calendar:
    """Return the court business days of the options (R5, R6, R9), before `closedDays`."""
    flag = check_bool(fn, "federalCourt", federal)
    rows = rows_for(fn, uf, "legalDeadline.R9")
    return Calendar(rows, lambda year: _court_holidays(year, federal=flag))


def _read(fn: str, date: str, days: int, closed_days: Sequence[str]) -> tuple[int, set[int]]:
    """Check `days`, then `closedDays`, then `date`, in that order (C-SIG-12)."""
    if type(days) is not int or days < 1:
        msg = "days must be a whole number, 1 or more"
        raise bad_argument(fn, "days", "legalDeadline.R2", msg)
    items = closed_days if isinstance(closed_days, (list, tuple)) else [None]
    closed: set[int] = set()
    for item in items:
        day = parse_day(item)
        if day is None:
            msg = "closedDays must be a list of dates"
            raise bad_argument(fn, "closedDays", "legalDeadline.R3", msg)
        closed.add(day)
    start = parse_day(date)
    if start is None:
        msg = f"{fn}: the date is not a real day"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, msg, rule="legalDeadline.R1")
    return start, closed


def _nth(fn: str, start: int, n: int, counts: Callable[[int], bool]) -> int:
    """Return the n-th day after `start` that counts, or `start` when n is 0."""
    day = start
    left = n
    while left > 0:
        # Each counting day is at least one day away, so a huge n is out of range at once.
        if left > LAST - day:
            msg = f"{fn}: the due day is after 9999-12-31"
            raise BrasilInterfaceError(ErrorKind.OUT_OF_RANGE, fn, msg, rule="legalDeadline.R14")
        day += 1
        if counts(day):
            left -= 1
    return day


def get_civil_due_date(
    date: str,
    days: int,
    closed_days: Sequence[str],
    *,
    uf: str | None = None,
    federal_court: bool = False,
) -> str:
    """Return the due day of a deadline in business days, under the CPC and the CLT (R7).

    `date` is the start day: it is not counted. 20 December to 20 January suspends the count.
    `closed_days` lists the days without court hours that federal and state law do not set
    (municipal holidays, optional days off, suspensions); pass `[]` for none. Raises invalid_input
    for a bad date, invalid_argument for bad `days`, `closed_days` or options, unsupported for a UF
    whose holidays are on hold, out_of_range past 9999-12-31.
    """
    fn = "legalDeadline.getCivilDueDate"
    calendar = _court_calendar(fn, uf, federal_court)
    start, closed = _read(fn, date, days, closed_days)

    def is_open(day: int) -> bool:
        return _outside_recess(day) and calendar.business(day) and day not in closed

    return iso_date(_nth(fn, start, days, is_open))


def _criminal_due_date(
    fn: str,
    date: str,
    days: int,
    closed_days: Sequence[str],
    count: _Count,
) -> str:
    """Return the due day of a deadline in calendar days, under the CPP (R10, R11).

    The count starts on the first day with court hours after `date`, and a due day without court
    hours moves to the next one that has them. `count.recess` suspends the count from 20 December
    to 20 January (R8).
    """
    start, closed = _read(fn, date, days, closed_days)
    calendar, recess = count

    def counts(day: int) -> bool:
        return not recess or _outside_recess(day)

    def is_open(day: int) -> bool:
        return counts(day) and calendar.business(day) and day not in closed

    last = _nth(fn, _nth(fn, start, 1, is_open), days - 1, counts)
    return iso_date(_nth(fn, last - 1, 1, is_open))


def get_criminal_due_date(
    date: str,
    days: int,
    closed_days: Sequence[str],
    *,
    uf: str | None = None,
    federal_court: bool = False,
) -> str:
    """Return the due day of a deadline in calendar days, under the CPP (R8, R10, R11).

    20 December to 20 January suspends the count. `closed_days` and the errors are those of
    `get_civil_due_date`.
    """
    fn = "legalDeadline.getCriminalDueDate"
    count = _Count(_court_calendar(fn, uf, federal_court), recess=True)
    return _criminal_due_date(fn, date, days, closed_days, count)


def get_urgent_criminal_due_date(
    date: str,
    days: int,
    closed_days: Sequence[str],
    *,
    uf: str | None = None,
    federal_court: bool = False,
) -> str:
    """Return the due day of an urgent criminal deadline, under CPP art. 798-A (R8, R10, R11).

    The count does not stop from 20 December to 20 January. It is for a defendant in custody, Lei
    Maria da Penha and urgent measures. `closed_days` and the errors are those of
    `get_civil_due_date`.
    """
    fn = "legalDeadline.getUrgentCriminalDueDate"
    count = _Count(_court_calendar(fn, uf, federal_court), recess=False)
    return _criminal_due_date(fn, date, days, closed_days, count)


def get_administrative_due_date(
    date: str,
    days: int,
    closed_days: Sequence[str],
    *,
    uf: str | None = None,
) -> str:
    """Return the due day of a deadline in calendar days, under Lei 9.784/1999 (R12).

    Nothing suspends it, and a due day that is not a business day moves to the next one.
    `closed_days` and the errors are those of `get_civil_due_date`.
    """
    fn = "legalDeadline.getAdministrativeDueDate"
    calendar = Calendar(rows_for(fn, uf, "legalDeadline.R9"))
    start, closed = _read(fn, date, days, closed_days)
    last = _nth(fn, start, days, lambda _day: True)
    return iso_date(_nth(fn, last - 1, 1, lambda day: calendar.business(day) and day not in closed))
