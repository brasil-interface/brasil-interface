# Copyright 2023-2026 Pietro Bondioli
"""CLT termination pay calculation aid (termination.R1 to termination.R7)."""

from dataclasses import replace
from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, termination

_BASE = termination.TerminationInput(
    gross_salary="3000.00",
    admission_date="2024-01-15",
    termination_date="2026-06-15",
    termination_type="dismissal_without_cause",
    notice_mode="indemnified",
    fgts_balance="7200.00",
)


def _input(**overrides: object) -> termination.TerminationInput:
    return replace(_BASE, **cast("dict[str, str]", overrides))


def test_dismissal_without_cause_indemnified() -> None:
    """Proportional notice projects service time and pays 40% FGTS fine."""
    result = termination.calculate(_input())
    assert result == termination.TerminationResult(
        salary_balance="1500.00",
        notice_days=36,
        notice_pay="3600.00",
        thirteenth_proportional="1750.00",
        proportional_vacation="1500.00",
        proportional_vacation_third="500.00",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="8850.00",
        fgts_fine="2880.00",
    )


def test_mutual_agreement_indemnified() -> None:
    """Mutual agreement pays 50% notice and 20% FGTS fine."""
    result = termination.calculate(_input(termination_type="mutual_agreement"))
    assert result == termination.TerminationResult(
        salary_balance="1500.00",
        notice_days=36,
        notice_pay="1800.00",
        thirteenth_proportional="1750.00",
        proportional_vacation="1500.00",
        proportional_vacation_third="500.00",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="7050.00",
        fgts_fine="1440.00",
    )


def test_resignation_worked_and_rounding() -> None:
    """Resignation has 30 notice days, zero notice pay, zero FGTS fine, half-up 1/3."""
    result = termination.calculate(
        _input(termination_type="resignation", notice_mode="worked"),
    )
    assert result == termination.TerminationResult(
        salary_balance="1500.00",
        notice_days=30,
        notice_pay="0.00",
        thirteenth_proportional="1500.00",
        proportional_vacation="1250.00",
        proportional_vacation_third="416.67",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="4666.67",
        fgts_fine="0.00",
    )


def test_dismissal_for_cause_waived() -> None:
    """Dismissal for cause pays only salary balance and any expired vacation."""
    result = termination.calculate(
        _input(
            termination_type="dismissal_for_cause",
            notice_mode="waived",
            expired_vacation_periods=1,
        ),
    )
    assert result == termination.TerminationResult(
        salary_balance="1500.00",
        notice_days=0,
        notice_pay="0.00",
        thirteenth_proportional="0.00",
        proportional_vacation="0.00",
        proportional_vacation_third="0.00",
        expired_vacation="3000.00",
        expired_vacation_third="1000.00",
        total_gross="5500.00",
        fgts_fine="0.00",
    )


def test_notice_capped_at_90_days_and_day_31_clamped() -> None:
    """Notice caps at 90 days after 20+ years; salary balance caps at 30 days."""
    result = termination.calculate(
        _input(
            gross_salary="3000",
            admission_date="2000-01-31",
            termination_date="2026-03-31",
            notice_mode="worked",
            fgts_balance=None,
        ),
    )
    assert result == termination.TerminationResult(
        salary_balance="3000.00",
        notice_days=90,
        notice_pay="0.00",
        thirteenth_proportional="750.00",
        proportional_vacation="500.00",
        proportional_vacation_third="166.67",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="4416.67",
        fgts_fine="0.00",
    )


def test_same_month_short_tenure_under_15_days() -> None:
    """Tenure under 15 days in the same month accrues zero 13th and vacation avos."""
    result = termination.calculate(
        _input(
            gross_salary="3000.5",
            admission_date="2026-06-10",
            termination_date="2026-06-20",
            termination_type="resignation",
            notice_mode="waived",
        ),
    )
    assert result.salary_balance == "1100.18"
    assert result.thirteenth_proportional == "0.00"
    assert result.proportional_vacation == "0.00"


def test_same_month_inclusive_15_days_vacation_avo() -> None:
    """Exactly 15 inclusive days accrues 1/12 of 13th and proportional vacation."""
    result = termination.calculate(
        _input(
            admission_date="2026-01-01",
            termination_date="2026-01-15",
            termination_type="resignation",
            notice_mode="worked",
        ),
    )
    assert result == termination.TerminationResult(
        salary_balance="1500.00",
        notice_days=30,
        notice_pay="0.00",
        thirteenth_proportional="250.00",
        proportional_vacation="250.00",
        proportional_vacation_third="83.33",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="2083.33",
        fgts_fine="0.00",
    )


def test_cross_year_notice_projection_and_anniversary_crossing() -> None:
    """Indemnified notice crossing year-end and anniversary counts all avos."""
    result = termination.calculate(
        _input(
            admission_date="2024-01-15",
            termination_date="2025-12-20",
            termination_type="dismissal_without_cause",
            notice_mode="indemnified",
        ),
    )
    assert result == termination.TerminationResult(
        salary_balance="2000.00",
        notice_days=33,
        notice_pay="3300.00",
        thirteenth_proportional="3250.00",
        proportional_vacation="3000.00",
        proportional_vacation_third="1000.00",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="12550.00",
        fgts_fine="2880.00",
    )


def test_notice_projection_crossing_midyear_anniversary() -> None:
    """Notice crossing a mid-year anniversary adds 12 vacation avos plus fraction."""
    result = termination.calculate(
        _input(
            admission_date="2024-07-01",
            termination_date="2026-06-15",
            termination_type="dismissal_without_cause",
            notice_mode="indemnified",
        ),
    )
    assert result == termination.TerminationResult(
        salary_balance="1500.00",
        notice_days=33,
        notice_pay="3300.00",
        thirteenth_proportional="1750.00",
        proportional_vacation="3250.00",
        proportional_vacation_third="1083.33",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="10883.33",
        fgts_fine="2880.00",
    )


def test_leap_day_admission_and_before_anniversary_month_day() -> None:
    """Leap day admission clamps anniversary in non-leap years; earlier day decrements months."""
    result = termination.calculate(
        _input(
            gross_salary="3600.00",
            admission_date="2024-02-29",
            termination_date="2025-05-10",
            termination_type="resignation",
            notice_mode="worked",
        ),
    )
    assert result == termination.TerminationResult(
        salary_balance="1200.00",
        notice_days=30,
        notice_pay="0.00",
        thirteenth_proportional="1200.00",
        proportional_vacation="600.00",
        proportional_vacation_third="200.00",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="3200.00",
        fgts_fine="0.00",
    )


def test_termination_before_anniversary_date() -> None:
    """Termination before the admission month/day decrements completed years."""
    result = termination.calculate(
        _input(
            admission_date="2024-08-15",
            termination_date="2026-06-15",
            notice_mode="worked",
        ),
    )
    assert result == termination.TerminationResult(
        salary_balance="1500.00",
        notice_days=33,
        notice_pay="0.00",
        thirteenth_proportional="1500.00",
        proportional_vacation="2500.00",
        proportional_vacation_third="833.33",
        expired_vacation="0.00",
        expired_vacation_third="0.00",
        total_gross="6333.33",
        fgts_fine="2880.00",
    )


def test_full_month_february_pays_30_days() -> None:
    """Full February ending on day 28 or 29 pays 30/30; partial same-month stays actual."""
    full_prev_adm = termination.calculate(
        _input(
            admission_date="2025-01-10",
            termination_date="2026-02-28",
            termination_type="dismissal_for_cause",
            notice_mode="waived",
        ),
    )
    assert full_prev_adm.salary_balance == "3000.00"

    full_same_month = termination.calculate(
        _input(
            admission_date="2024-02-01",
            termination_date="2024-02-29",
            termination_type="dismissal_for_cause",
            notice_mode="waived",
        ),
    )
    assert full_same_month.salary_balance == "3000.00"

    partial_same_month = termination.calculate(
        _input(
            admission_date="2026-02-02",
            termination_date="2026-02-28",
            termination_type="dismissal_for_cause",
            notice_mode="waived",
        ),
    )
    assert partial_same_month.salary_balance == "2700.00"


def test_invalid_inputs() -> None:
    """Bad types, dates, enums, decimals, and periods raise invalid_argument."""
    cases: list[tuple[object, str, str]] = [
        ("not a record", "fields", "termination.R1"),
        (_input(gross_salary="-10.00"), "grossSalary", "termination.R1"),
        (_input(gross_salary="10.123"), "grossSalary", "termination.R1"),
        (_input(gross_salary=cast("str", 3000)), "grossSalary", "termination.R1"),
        (_input(admission_date="2026-02-30"), "admissionDate", "termination.R1"),
        (_input(termination_date="not-a-date"), "terminationDate", "termination.R1"),
        (
            _input(admission_date="2026-06-15", termination_date="2024-01-15"),
            "terminationDate",
            "termination.R1",
        ),
        (_input(termination_type="invalid"), "terminationType", "termination.R2"),
        (_input(notice_mode="invalid"), "noticeMode", "termination.R2"),
        (_input(expired_vacation_periods=-1), "expiredVacationPeriods", "termination.R1"),
        (
            _input(expired_vacation_periods=bool(1)),
            "expiredVacationPeriods",
            "termination.R1",
        ),
        (_input(fgts_balance="00.50"), "fgtsBalance", "termination.R1"),
    ]
    for bad_input, field, rule in cases:
        with pytest.raises(BrasilInterfaceError) as caught:
            termination.calculate(cast("termination.TerminationInput", bad_input))
        assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
        assert caught.value.field == field
        assert caught.value.rule == rule
