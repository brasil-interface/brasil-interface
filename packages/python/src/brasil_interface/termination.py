# Copyright 2023-2026 Pietro Bondioli
"""Itemized CLT termination pay calculation aid (termination.R1 to termination.R7)."""

import calendar
import datetime as dt
import re
from dataclasses import dataclass
from typing import Final, NamedTuple

from brasil_interface._isodate import parse_day
from brasil_interface.errors import bad_argument

__all__ = [
    "TerminationInput",
    "TerminationResult",
    "calculate",
]

_DECIMAL_RE: Final = re.compile(r"(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?")
_TERMINATION_TYPES: Final = frozenset(
    {
        "dismissal_without_cause",
        "dismissal_for_cause",
        "resignation",
        "mutual_agreement",
    },
)
_NOTICE_MODES: Final = frozenset({"worked", "indemnified", "waived"})
_CENTS_SCALE: Final = 100
_MONTH_DAYS: Final = 30
_MIN_AVO_DAYS: Final = 15
_MONTHS_IN_YEAR: Final = 12
_BASE_NOTICE_DAYS: Final = 30
_NOTICE_DAYS_PER_YEAR: Final = 3
_MAX_NOTICE_DAYS: Final = 90
_AGREEMENT_NOTICE_DIV: Final = 60
_THIRD_DIV: Final = 3
_FGTS_DISMISSAL_PCT: Final = 40
_FGTS_AGREEMENT_PCT: Final = 20
_FN: Final = "termination.calculate"
# The Gregorian calendar repeats after 400 years.
_CYCLE_YEARS: Final = 400
_CYCLE_DAYS: Final = 146_097


class _Day(NamedTuple):
    """A calendar day. The notice may end after year 9999, where `dt.date` stops."""

    year: int
    month: int
    day: int

    def ordinal(self) -> int:
        """Count the days since year 1, as `dt.date.toordinal` does."""
        cycles = self.year // dt.MAXYEAR
        date = dt.date(self.year - cycles * _CYCLE_YEARS, self.month, self.day)
        return date.toordinal() + cycles * _CYCLE_DAYS

    def plus(self, days: int) -> "_Day":
        """Give the day that many days later."""
        cycles = self.year // dt.MAXYEAR
        date = dt.date.fromordinal(self.ordinal() - cycles * _CYCLE_DAYS + days)
        return _Day(date.year + cycles * _CYCLE_YEARS, date.month, date.day)


@dataclass(frozen=True, slots=True)
class TerminationInput:
    """Input for `calculate`."""

    gross_salary: str
    admission_date: str
    termination_date: str
    termination_type: str
    notice_mode: str
    expired_vacation_periods: int | None = None
    fgts_balance: str | None = None


@dataclass(frozen=True, slots=True)
class TerminationResult:
    """Itemized result of `calculate` (calculation aid only, not legal advice)."""

    salary_balance: str
    notice_days: int
    notice_pay: str
    thirteenth_proportional: str
    proportional_vacation: str
    proportional_vacation_third: str
    expired_vacation: str
    expired_vacation_third: str
    total_gross: str
    fgts_fine: str


def _parse_date(field: str, value: object) -> _Day:
    day = parse_day(value)
    if day is None:
        raise bad_argument(_FN, field, "termination.R1", f"{field} must be an ISO date YYYY-MM-DD")
    date = dt.date.fromordinal(day)
    return _Day(date.year, date.month, date.day)


def _parse_cents(field: str, value: object) -> int:
    if not isinstance(value, str) or _DECIMAL_RE.fullmatch(value) is None:
        msg = f"{field} must be a non-negative decimal with at most 2 decimal places"
        raise bad_argument(_FN, field, "termination.R1", msg)
    whole, _, frac = value.partition(".")
    return int(whole) * _CENTS_SCALE + int(frac.ljust(2, "0"))


def _format_cents(cents: int) -> str:
    whole, frac = divmod(cents, _CENTS_SCALE)
    return f"{whole}.{frac:02d}"


def _div_half_up(num: int, den: int) -> int:
    return (num + den // 2) // den


def _completed_years(adm: _Day, end: _Day) -> int:
    years = end.year - adm.year
    if (end.month, end.day) < (adm.month, adm.day):
        years -= 1
    return max(0, years)


def _add_years_clamped(date: _Day, years: int) -> _Day:
    year = date.year + years
    day = min(date.day, calendar.monthrange(year, date.month)[1])
    return _Day(year, date.month, day)


def _check_choice(field: str, value: object, allowed: frozenset[str]) -> str:
    if not isinstance(value, str) or value not in allowed:
        raise bad_argument(_FN, field, "termination.R2", f"invalid {field}")
    return value


def _parse_periods(value: object) -> int:
    if value is None:
        return 0
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        msg = "expiredVacationPeriods must be a non-negative integer"
        raise bad_argument(_FN, "expiredVacationPeriods", "termination.R1", msg)
    return value


def _notice(
    gross: int,
    adm: _Day,
    term: _Day,
    ttype: str,
    mode: str,
) -> tuple[int, int, _Day]:
    yrs = _completed_years(adm, term)
    if ttype in ("dismissal_without_cause", "mutual_agreement"):
        days = min(_MAX_NOTICE_DAYS, _BASE_NOTICE_DAYS + _NOTICE_DAYS_PER_YEAR * yrs)
    elif ttype == "resignation":
        days = _BASE_NOTICE_DAYS
    else:
        days = 0

    if mode == "indemnified" and ttype == "dismissal_without_cause":
        return days, _div_half_up(gross * days, _MONTH_DAYS), term.plus(days)
    if mode == "indemnified" and ttype == "mutual_agreement":
        return (
            days,
            _div_half_up(gross * days, _AGREEMENT_NOTICE_DIV),
            term.plus(days),
        )
    return days, 0, term


def _thirteenth_avos(adm: _Day, term: _Day, eff_end: _Day) -> int:
    start_13 = max(adm, _Day(term.year, 1, 1))
    year, month = start_13.year, start_13.month
    avos = 0
    while (year, month) <= (eff_end.year, eff_end.month):
        m_start = (
            start_13 if (year, month) == (start_13.year, start_13.month) else _Day(year, month, 1)
        )
        m_end = (
            eff_end
            if (year, month) == (eff_end.year, eff_end.month)
            else _Day(year, month, calendar.monthrange(year, month)[1])
        )
        if m_end.ordinal() - m_start.ordinal() + 1 >= _MIN_AVO_DAYS:
            avos += 1
        if month == _MONTHS_IN_YEAR:
            year += 1
            month = 1
        else:
            month += 1
    return avos


def _thirteenth_and_vacation(
    gross: int,
    adm: _Day,
    term: _Day,
    eff_end: _Day,
    ttype: str,
) -> tuple[int, int]:
    if ttype == "dismissal_for_cause":
        return 0, 0

    thirteenth = _div_half_up(gross * _thirteenth_avos(adm, term, eff_end), _MONTHS_IN_YEAR)

    anniv_years = _completed_years(adm, eff_end)
    anniv = _add_years_clamped(adm, anniv_years)
    months = (eff_end.year - anniv.year) * _MONTHS_IN_YEAR + (eff_end.month - anniv.month)
    if eff_end.day < anniv.day:
        months -= 1
    total_month = anniv.month - 1 + months
    ny = anniv.year + total_month // _MONTHS_IN_YEAR
    nm = total_month % _MONTHS_IN_YEAR + 1
    nd = min(anniv.day, calendar.monthrange(ny, nm)[1])
    rem_days = eff_end.ordinal() - _Day(ny, nm, nd).ordinal() + 1
    crossed = anniv_years - _completed_years(adm, term)
    avos_vac = months + crossed * _MONTHS_IN_YEAR + (1 if rem_days >= _MIN_AVO_DAYS else 0)
    prop_vac = _div_half_up(gross * avos_vac, _MONTHS_IN_YEAR)
    return thirteenth, prop_vac


def _fgts_fine(fgts_balance: int, ttype: str) -> int:
    if ttype == "dismissal_without_cause":
        return _div_half_up(fgts_balance * _FGTS_DISMISSAL_PCT, _CENTS_SCALE)
    if ttype == "mutual_agreement":
        return _div_half_up(fgts_balance * _FGTS_AGREEMENT_PCT, _CENTS_SCALE)
    return 0


def _require_input(fields: object) -> TerminationInput:
    if not isinstance(fields, TerminationInput):
        raise bad_argument(_FN, "fields", "termination.R1", "fields must be a record")
    return fields


def calculate(fields: TerminationInput) -> TerminationResult:
    """Compute itemized CLT termination pay components (calculation aid only, not legal advice)."""
    record = _require_input(fields)
    gross = _parse_cents("grossSalary", record.gross_salary)
    adm = _parse_date("admissionDate", record.admission_date)
    term = _parse_date("terminationDate", record.termination_date)
    if term < adm:
        msg = "terminationDate must be on or after admissionDate"
        raise bad_argument(_FN, "terminationDate", "termination.R1", msg)

    ttype = _check_choice("terminationType", record.termination_type, _TERMINATION_TYPES)
    notice_mode = _check_choice("noticeMode", record.notice_mode, _NOTICE_MODES)
    exp_vac_periods = _parse_periods(record.expired_vacation_periods)
    fgts_balance = (
        0 if record.fgts_balance is None else _parse_cents("fgtsBalance", record.fgts_balance)
    )

    same_month = (adm.year, adm.month) == (term.year, term.month)
    is_last_day = term.day == calendar.monthrange(term.year, term.month)[1]
    if is_last_day and (not same_month or adm.day == 1):
        days_worked = _MONTH_DAYS
    elif same_month:
        days_worked = min(term.day - adm.day + 1, _MONTH_DAYS)
    else:
        days_worked = min(term.day, _MONTH_DAYS)
    salary_balance = _div_half_up(gross * days_worked, _MONTH_DAYS)
    notice_days, notice_pay, eff_end = _notice(gross, adm, term, ttype, notice_mode)
    thirteenth, prop_vac = _thirteenth_and_vacation(gross, adm, term, eff_end, ttype)
    prop_vac_third = _div_half_up(prop_vac, _THIRD_DIV)
    exp_vac = gross * exp_vac_periods
    exp_vac_third = _div_half_up(exp_vac, _THIRD_DIV)
    total_gross = (
        salary_balance
        + notice_pay
        + thirteenth
        + prop_vac
        + prop_vac_third
        + exp_vac
        + exp_vac_third
    )

    return TerminationResult(
        salary_balance=_format_cents(salary_balance),
        notice_days=notice_days,
        notice_pay=_format_cents(notice_pay),
        thirteenth_proportional=_format_cents(thirteenth),
        proportional_vacation=_format_cents(prop_vac),
        proportional_vacation_third=_format_cents(prop_vac_third),
        expired_vacation=_format_cents(exp_vac),
        expired_vacation_third=_format_cents(exp_vac_third),
        total_gross=_format_cents(total_gross),
        fgts_fine=_format_cents(_fgts_fine(fgts_balance, ttype)),
    )
