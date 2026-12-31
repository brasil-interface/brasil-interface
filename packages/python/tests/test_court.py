# Copyright 2023-2026 Pietro Bondioli
"""Court, the 107 J.TR codes of the CNJ case number (court.R1 to R7)."""

from typing import cast

import pytest

from brasil_interface import court
from brasil_interface.court import CourtInfo

TABLE_SIZE = 107


@pytest.mark.parametrize("value", ["8.26", "826", "8-26", " 8 26 ", "8..26", "826" + " " * 253])
def test_get_finds_a_code_with_separators_at_any_place(value: str) -> None:
    """The dot, the hyphen and the space go (C-NORM-3, R4)."""
    assert court.is_valid(value)
    assert court.get(value) == CourtInfo(
        "826",
        "8",
        "26",
        "TJSP",
        "Tribunal de Justiça de São Paulo",
    )


@pytest.mark.parametrize(("value", "acronym"), [("6.25", "TRE-SE"), ("6.26", "TRE-SP")])
def test_get_follows_the_annex_order_of_the_states(value: str, acronym: str) -> None:
    """Annex IV gives 25 to Sergipe and 26 to São Paulo (R2)."""
    info = court.get(value)
    assert info is not None
    assert info.acronym == acronym


@pytest.mark.parametrize(
    "value",
    [
        "4.07",
        "6.90",
        "8.28",
        "9.14",
        "8/26",
        "82",
        "8260",
        "\uff18\uff12\uff16",  # fullwidth digits
        "",
        "826" + " " * 254,
        cast("str", None),
        cast("str", 826),
    ],
)
def test_get_is_none_for_anything_else(value: str) -> None:
    """A code outside the table, a wrong shape or a non-text value never raises (R5, R6)."""
    assert not court.is_valid(value)
    assert court.get(value) is None


def test_list_returns_the_107_codes_in_ascending_order() -> None:
    """The full table, in code order (R7)."""
    codes = [info.code for info in court.list()]
    assert len(codes) == TABLE_SIZE
    assert codes == sorted(codes)
