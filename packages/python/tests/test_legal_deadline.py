# Copyright 2023-2026 Pietro Bondioli
"""Due days of legal deadlines (legalDeadline.R1 to R14)."""

from collections.abc import Callable

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind
from brasil_interface.legal_deadline import (
    get_administrative_due_date,
    get_civil_due_date,
    get_criminal_due_date,
    get_urgent_criminal_due_date,
)

ALL: list[Callable[..., str]] = [
    get_civil_due_date,
    get_criminal_due_date,
    get_urgent_criminal_due_date,
    get_administrative_due_date,
]


def _error_of(fn: Callable[..., str], *args: object, **kwargs: object) -> BrasilInterfaceError:
    with pytest.raises(BrasilInterfaceError) as caught:
        fn(*args, **kwargs)
    return caught.value


def test_counts_court_business_days_in_a_civil_deadline() -> None:
    """The civil count skips weekends and holidays, and the start day is not counted (R7)."""
    assert get_civil_due_date("2026-03-02", 15, []) == "2026-03-23"
    assert get_civil_due_date("2026-03-02", 15, ("2026-03-19", "2026-03-19")) == "2026-03-24"
    assert get_civil_due_date("2026-07-08", 1, [], uf="SP") == "2026-07-10"


def test_suspends_the_count_from_20_december_to_20_january() -> None:
    """20 December to 20 January suspends the civil and criminal counts, not the urgent one (R8)."""
    assert get_civil_due_date("2025-12-19", 5, []) == "2026-01-27"
    assert get_criminal_due_date("2025-12-17", 5, []) == "2026-01-23"
    assert get_urgent_criminal_due_date("2025-12-17", 5, []) == "2025-12-22"


@pytest.mark.parametrize(
    ("day", "plain", "court"),
    [
        ("2026-02-13", "2026-02-16", "2026-02-18"),
        ("2026-03-31", "2026-04-01", "2026-04-06"),
        ("2026-08-10", "2026-08-11", "2026-08-12"),
        ("2027-10-29", "2027-11-01", "2027-11-03"),
        ("2026-12-18", "2026-12-21", "2027-01-07"),
    ],
)
def test_adds_the_holidays_of_the_federal_courts(day: str, plain: str, court: str) -> None:
    """Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January (R6)."""
    assert get_urgent_criminal_due_date(day, 1, []) == plain
    assert get_urgent_criminal_due_date(day, 1, [], federal_court=True) == court


def test_moves_a_criminal_or_administrative_due_day_that_is_not_a_business_day() -> None:
    """A due day on a weekend or a holiday moves on (R11, R12)."""
    assert get_criminal_due_date("2026-03-05", 3, []) == "2026-03-09"
    assert get_administrative_due_date("2026-04-11", 10, []) == "2026-04-22"
    assert get_administrative_due_date("2026-03-02", 10, ["2026-03-12"]) == "2026-03-13"


def test_closed_days_are_read_and_never_changed() -> None:
    """A list of closed days is read and left as the caller gave it."""
    closed = ["2026-03-19"]
    assert get_civil_due_date("2026-03-02", 15, closed) == "2026-03-24"
    assert closed == ["2026-03-19"]


def test_checks_the_options_days_closed_days_and_date_in_that_order() -> None:
    """Options first, then days (R2), closedDays (R3) and the start day (R1)."""
    for fn in ALL:
        assert _error_of(fn, "x", 0, [], uf="XX").rule == "C-NORM-9"
        assert _error_of(fn, "x", 1, [], uf="ES").kind == ErrorKind.UNSUPPORTED
        for days in (0, 1.5, "3", True):
            err = _error_of(fn, "x", days, [])
            assert (err.kind, err.rule) == (ErrorKind.INVALID_ARGUMENT, "legalDeadline.R2")
        # A closed day that is not a list, or an item that is no date, is closedDays (R3).
        for closed in (None, "2026-03-02", ["2026-02-30"], [1]):
            err = _error_of(fn, "x", 1, closed)
            assert (err.kind, err.rule) == (ErrorKind.INVALID_ARGUMENT, "legalDeadline.R3")
        err = _error_of(fn, "2026-02-30", 1, [])
        assert (err.kind, err.rule) == (ErrorKind.INVALID_INPUT, "legalDeadline.R1")


def test_refuses_a_due_day_after_9999_12_31_at_once_for_a_huge_count() -> None:
    """A due day past the last day is out_of_range (R14); a huge count does not walk the days."""
    for fn in ALL:
        for days in (1, 10**300):
            err = _error_of(fn, "9999-12-31", days, [])
            assert (err.kind, err.rule) == (ErrorKind.OUT_OF_RANGE, "legalDeadline.R14")
    assert get_administrative_due_date("9999-12-30", 1, []) == "9999-12-31"
