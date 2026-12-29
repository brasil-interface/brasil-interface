# Copyright 2023-2026 Pietro Bondioli
"""The holiday rows and the business days that `date` and `legal_deadline` share. Internal."""

import datetime as dt
from collections.abc import Callable, Iterable

from brasil_interface._data import DATE_HOLIDAYS, DateHolidaysRow
from brasil_interface._isodate import day_of, iso_date, weekday
from brasil_interface._uf import uf_of
from brasil_interface.errors import BrasilInterfaceError, ErrorKind


def day_in(year: int, month: int, day: int) -> int:
    """Return the day of a year, month and day known to exist."""
    return dt.date(year, month, day).toordinal()


def easter(year: int) -> int:
    """Return the day of Easter Sunday (date.R11: Meeus, Jones and Butcher)."""
    a = year % 19
    b, c = divmod(year, 100)
    d, e = divmod(b, 4)
    f = (b + 8) // 25
    g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30
    i, k = divmod(c, 4)
    el = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * el) // 451
    n = h + el - 7 * m + 114
    return day_in(year, n // 31, n % 31 + 1)


def day_of_rule(rule: str, year: int) -> int:
    """Return the day a row's rule gives in a year: `MM-DD`, `easter+n`, or date.R13."""
    if rule.startswith("easter"):
        return easter(year) + int(rule[len("easter") :])
    if rule == "date.R13":
        # SC, 25 November: a weekday moves to the next Sunday.
        day = day_in(year, 11, 25)
        w = weekday(day)
        return day if w in (0, 6) else day + 7 - w
    return day_in(year, int(rule[:2]), int(rule[3:]))


def date_of(row: DateHolidaysRow, year: int) -> str | None:
    """Return the date a row gives in a year, or None if its law is not in force (date.R5)."""
    date = iso_date(day_of_rule(row.rule, year))
    if (row.valid_from or date) <= date <= (row.valid_until or date):
        return date
    return None


def rows_for(fn: str, uf: str | None, rule: str = "date.R7") -> list[DateHolidaysRow]:
    """Return the national and UF holiday rows. A UF with a row on hold is unsupported (`rule`)."""
    scope = "BR" if uf is None else uf_of(fn, uf)
    rows = [row for row in DATE_HOLIDAYS if row.uf in ("BR", scope)]
    if any(row.answer == "unsupported" for row in rows):
        msg = f"{fn}: the holidays of {scope} are on hold"
        raise BrasilInterfaceError(ErrorKind.UNSUPPORTED, fn, msg, rule=rule)
    return [row for row in rows if row.answer == "holiday"]


class Calendar:
    """The business days of one scope (date.R17), less the days `closed` gives for a year.

    Holidays are read once per year (DEC-261).
    """

    def __init__(
        self,
        rows: list[DateHolidaysRow],
        closed: Callable[[int], Iterable[int]] | None = None,
    ) -> None:
        self._rows = rows
        self._closed = closed
        self._years: dict[int, set[int]] = {}

    def business(self, day: int) -> bool:
        """Monday to Friday, and not a holiday of the scope."""
        if weekday(day) in (0, 6):
            return False
        year = dt.date.fromordinal(day).year
        if year not in self._years:
            dates = (date_of(row, year) for row in self._rows)
            days = {day_of(d) for d in dates if d is not None}
            if self._closed is not None:
                days.update(self._closed(year))
            self._years[year] = days
        return day not in self._years[year]
