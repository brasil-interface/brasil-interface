# Copyright 2023-2026 Pietro Bondioli
"""Rent adjusted by an index (rent.R1 to R8)."""

from typing import Final, cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, rent

FLAT: Final = ["0.00"] * 12


def _error_of(amount: object, rates: object) -> BrasilInterfaceError:
    """Return the error of adjust for these arguments."""
    with pytest.raises(BrasilInterfaceError) as caught:
        rent.adjust(cast("str", amount), cast("list[str]", rates))
    return caught.value


def test_multiplies_the_monthly_changes_and_rounds_half_up() -> None:
    """Each month multiplies the factor; the rent and the factor round half up (R4 to R6)."""
    assert rent.adjust("1000.00", ("1",) * 12) == rent.RentAdjustment(
        amount="1126.83",
        factor="1.12682503",
    )
    assert rent.adjust("1.00", ["0.5", *FLAT[1:]]).amount == "1.01"


def test_trims_the_amount_but_not_the_changes() -> None:
    """The amount is trimmed as currency.format does (R1); the items of the list are not (R2)."""
    assert rent.adjust(" 1000.00\n", FLAT).amount == "1000.00"
    error = _error_of("1000.00", ["0.52\n", *FLAT[1:]])
    assert (error.kind, error.rule, error.field) == (
        ErrorKind.INVALID_ARGUMENT,
        "rent.R2",
        "monthlyRates",
    )


def test_lowers_the_rent_when_the_index_falls() -> None:
    """A fall lowers the rent, with no floor (R7)."""
    assert rent.adjust("1000.00", ["-10", *FLAT[1:]]).amount == "900.00"


def test_takes_a_tuple_as_a_list() -> None:
    """The type is a sequence, so a tuple works like a list (R2)."""
    assert rent.adjust("1000.00", tuple(FLAT)) == rent.adjust("1000.00", FLAT)


@pytest.mark.parametrize("rates", [None, "0.52", {"0.52": 1}])
def test_refuses_a_list_that_is_not_a_list(rates: object) -> None:
    """A value that is not a list is rent.R2 on `monthlyRates` (R2)."""
    error = _error_of("1000.00", rates)
    assert (error.kind, error.rule, error.field) == (
        ErrorKind.INVALID_ARGUMENT,
        "rent.R2",
        "monthlyRates",
    )


@pytest.mark.parametrize("item", [1, None, "1000", "-100", "\u0661.5", "1,5", "1."])
def test_refuses_a_change_that_is_not_a_rate(item: object) -> None:
    """Each item is text in the SGS form and above -100 (R2)."""
    error = _error_of("1000.00", [item, *FLAT[1:]])
    assert (error.kind, error.rule) == (ErrorKind.INVALID_ARGUMENT, "rent.R2")


@pytest.mark.parametrize("months", [[], ["0.00"] * 601])
def test_counts_the_months_from_12_to_600(months: list[str]) -> None:
    """An adjustment is at least 12 months and at most 600 (R3)."""
    error = _error_of("1000.00", months)
    assert (error.kind, error.rule) == (ErrorKind.INVALID_ARGUMENT, "rent.R3")


@pytest.mark.parametrize("amount", ["x", "1000.001", "-1", "1,50", "1e3", 1000])
def test_refuses_an_amount_that_is_not_a_rent(amount: object) -> None:
    """The amount has ASCII digits and one or two places (R1)."""
    error = _error_of(amount, FLAT)
    assert (error.kind, error.rule) == (ErrorKind.INVALID_INPUT, "rent.R1")


def test_checks_the_changes_then_the_amount_then_the_limit() -> None:
    """The changes come first (R2, R3), then the amount (R1), then the limit (R8)."""
    assert _error_of("x", ["x"]).rule == "rent.R2"
    assert _error_of("x", []).rule == "rent.R3"
    assert _error_of("x", FLAT).rule == "rent.R1"
    for amount, rate in [
        ("1000000000000.00", "-50"),
        ("999999999999.99", "0.01"),
    ]:
        error = _error_of(amount, [rate, *FLAT[1:]])
        assert (error.kind, error.rule) == (ErrorKind.OUT_OF_RANGE, "rent.R8")
