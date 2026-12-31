# Copyright 2023-2026 Pietro Bondioli
"""CNES health facility types (cnesType.R1 to R4)."""

from typing import cast

import pytest

from brasil_interface import cnes_type
from brasil_interface.cnes_type import CnesTypeInfo

EXPECTED_COUNT = 39


@pytest.mark.parametrize("value", ["01", "02", "22", "73", "85", "1", "7", " 01 ", "\n73\n", " 1 "])
def test_is_valid_accepts_known_codes_with_padding_and_trimming(value: str) -> None:
    """1- or 2-digit known codes pass after trimming and zero-padding (R1, R2)."""
    assert cnes_type.is_valid(value)


@pytest.mark.parametrize(
    "value",
    [
        "00",
        "03",
        "06",
        "99",
        "0",
        "3",
        "6",
        "9",
        "",
        "   ",
        "001",
        "0 1",
        "1a",
        "01.",
        "\uff10\uff11",
        "\u0660\u0661",
    ],
)
def test_is_valid_rejects_unknown_codes_and_wrong_shapes(value: str) -> None:
    """Unknown codes, separators, non-ASCII digits and wrong lengths are false (R1, R2)."""
    assert not cnes_type.is_valid(value)


def test_is_valid_respects_non_string_and_length_cap() -> None:
    """Non-strings and inputs over 256 code points before trim are false (C-NORM-1, C-NORM-8)."""
    assert not cnes_type.is_valid(cast("str", None))
    assert not cnes_type.is_valid(cast("str", 1))
    assert cnes_type.is_valid("01" + " " * 254)
    assert not cnes_type.is_valid("01" + " " * 255)
    assert cnes_type.is_valid("1" + " " * 255)
    assert not cnes_type.is_valid("01" + " " * 253 + "😀")


def test_get_returns_record_with_canonical_code() -> None:
    """Get returns the canonical 2-digit code and verbatim description (R3)."""
    assert cnes_type.get("01") == CnesTypeInfo(code="01", description="POSTO DE SAUDE")
    assert cnes_type.get("1") == CnesTypeInfo(code="01", description="POSTO DE SAUDE")
    assert cnes_type.get(" 5 ") == CnesTypeInfo(code="05", description="HOSPITAL GERAL")
    assert cnes_type.get("85") == CnesTypeInfo(code="85", description="CENTRO DE IMUNIZACAO")


@pytest.mark.parametrize(
    "value",
    [
        "00",
        "03",
        "3",
        "99",
        "001",
        "0 1",
        "",
        "   ",
        "\uff10\uff11",
        "01" + " " * 255,
        cast("str", None),
    ],
)
def test_get_returns_none_for_unknown_or_malformed_input(value: str) -> None:
    """Get never raises and returns None when R1 or R2 fails (C-NULL-1)."""
    assert cnes_type.get(value) is None


def test_list_returns_all_39_records_in_ascending_code_order() -> None:
    """List returns all 39 records sorted by code and returns a fresh list (R4, C-NULL-2)."""
    rows = cnes_type.list()
    assert len(rows) == EXPECTED_COUNT
    assert rows[0] == CnesTypeInfo(code="01", description="POSTO DE SAUDE")
    assert rows[-1] == CnesTypeInfo(code="85", description="CENTRO DE IMUNIZACAO")
    assert [row.code for row in rows] == sorted(row.code for row in rows)
    rows.clear()
    assert len(cnes_type.list()) == EXPECTED_COUNT
