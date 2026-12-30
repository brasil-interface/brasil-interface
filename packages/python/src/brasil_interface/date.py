# Copyright 2023-2026 Pietro Bondioli
"""Holidays of Brazil and its UFs (date.R1 to R14) and business days (R17 to R20). Dates are ISO."""

from dataclasses import dataclass
from typing import Final

from brasil_interface._data import DateHolidaysRow
from brasil_interface._holidays import Calendar, date_of, rows_for
from brasil_interface._isodate import FIRST, LAST, iso_date, parse_day
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument
from brasil_interface.number import convert_to_words as number_words

__all__ = [
    "Holiday",
    "add_business_days",
    "convert_to_words",
    "difference_in_business_days",
    "get_holidays",
    "is_business_day",
    "is_holiday",
    "sub_business_days",
]

_LAST_YEAR: Final = 9999


@dataclass(frozen=True, slots=True)
class Holiday:
    """A holiday: its ISO date, its name, and the scope it is in (`BR` or a UF)."""

    date: str
    name: str
    scope: str


def _holiday(row: DateHolidaysRow, year: int) -> Holiday | None:
    date = date_of(row, year)
    if date is None or row.name is None:
        return None
    return Holiday(date, row.name, row.uf)


def is_holiday(date: str, *, uf: str | None = None) -> bool:
    """Return whether an ISO date is a holiday nationally, or in the UF (date.R1 to R7)."""
    rows = rows_for("date.isHoliday", uf)
    day = parse_day(date)
    return day is not None and any(date_of(row, int(date[:4])) == iso_date(day) for row in rows)


def get_holidays(year: int, *, uf: str | None = None) -> list[Holiday]:
    """Return the holidays of a year, nationally or in the UF, by date then scope."""
    fn = "date.getHolidays"
    rows = rows_for(fn, uf)
    if type(year) is not int or not 1 <= year <= _LAST_YEAR:
        raise bad_argument(fn, "year", "date.R16", "year must be 1 to 9999")
    found = (_holiday(row, year) for row in rows)
    return sorted(
        (h for h in found if h is not None),
        key=lambda h: (h.date, h.scope, h.name),
    )


def _out_of_range(fn: str, rule: str) -> BrasilInterfaceError:
    msg = f"{fn}: the result is outside 0001-01-01 to 9999-12-31"
    return BrasilInterfaceError(ErrorKind.OUT_OF_RANGE, fn, msg, rule=rule)


def is_business_day(date: str, *, uf: str | None = None) -> bool:
    """Return whether an ISO date is a business day: Monday to Friday, not a holiday (date.R17).

    A value that is not a date gives False (C-SIG-1, DEC-260). A bad UF raises, as is_holiday does.
    """
    calendar = Calendar(rows_for("date.isBusinessDay", uf))
    day = parse_day(date)
    return day is not None and calendar.business(day)


def _walk(date: str, n: int, uf: str | None, step: int) -> str:
    """Walk n business days, forward for step 1 and back for -1. n is checked first (C-SIG-12)."""
    fn, rule = (
        ("date.addBusinessDays", "date.R18") if step > 0 else ("date.subBusinessDays", "date.R19")
    )
    calendar = Calendar(rows_for(fn, uf))
    if type(n) is not int or n < 0:
        raise bad_argument(fn, "n", rule, "n must be a whole number, 0 or more")
    day = parse_day(date)
    if day is None:
        msg = f"{fn}: the date is not a real day"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, msg, rule="date.R2")
    # Each business day is at least one day away: more days than are left is out of range (DEC-261).
    room = LAST - day if step > 0 else day - FIRST
    if n > room:
        raise _out_of_range(fn, rule)
    cur, left = day, n
    while left:
        cur += step
        if not FIRST <= cur <= LAST:
            raise _out_of_range(fn, rule)
        if calendar.business(cur):
            left -= 1
    return iso_date(cur)


def add_business_days(date: str, n: int, *, uf: str | None = None) -> str:
    """Return the n-th business day after the date; n = 0 returns the date (date.R18)."""
    return _walk(date, n, uf, 1)


def sub_business_days(date: str, n: int, *, uf: str | None = None) -> str:
    """Return the n-th business day before the date; n = 0 returns the date (date.R19)."""
    return _walk(date, n, uf, -1)


def difference_in_business_days(start_date: str, end_date: str, *, uf: str | None = None) -> int:
    """Count the business days after start_date up to and including end_date (date.R20).

    When end_date is before start_date, the count is negative.
    """
    fn = "date.differenceInBusinessDays"
    calendar = Calendar(rows_for(fn, uf))
    start, end = parse_day(start_date), parse_day(end_date)
    if start is None or end is None:
        msg = f"{fn}: a date is not a real day"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, msg, rule="date.R2")
    lo, hi = (start, end) if start <= end else (end, start)
    count = sum(1 for day in range(lo + 1, hi + 1) if calendar.business(day))
    return count if start <= end else -count


_MONTHS: Final = (
    "janeiro",
    "fevereiro",
    "março",
    "abril",
    "maio",
    "junho",
    "julho",
    "agosto",
    "setembro",
    "outubro",
    "novembro",
    "dezembro",
)


def convert_to_words(value: str) -> str:
    """Write an ISO date out in words, as 2024-03-02 is in date.R22.

    Raises invalid_input for a value that is not an existing ISO date (date.R21).
    """
    fn = "date.convertToWords"
    if parse_day(value) is None:
        msg = f"{fn}: value is not an ISO date"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, msg, rule="date.R21")
    day = "primeiro" if int(value[8:]) == 1 else number_words(value[8:])
    month = _MONTHS[int(value[5:7]) - 1]
    return f"{day} de {month} de {number_words(value[:4])}"
