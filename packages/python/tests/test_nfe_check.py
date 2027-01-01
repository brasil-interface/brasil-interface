# Copyright 2023-2026 Pietro Bondioli
"""Pre-send NF-e field checker (nfeCheck.R1 to nfeCheck.R4)."""

from collections.abc import Callable
from typing import Any, cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, nfe_check

KEY = "35260747300005000101550010000000011000000013"
BAD_KEY = "35260747300005000101550010000000011000000014"
ISSUER = "47.300.005/0001-01"
OTHER_ISSUER = "11.222.333/0001-81"


def test_expected_total_computes_w16_formula() -> None:
    """Computes vProd - vDesc - vICMSDeson + additions in cents."""
    expected = 11000
    assert nfe_check.expected_total(10000, 500, 200, 1700) == expected
    assert nfe_check.expected_total(0, 0, 0, 0) == 0


@pytest.mark.parametrize(
    "args",
    [
        (-1, 0, 0, 0),
        (0, -1, 0, 0),
        (0, 0, -1, 0),
        (0, 0, 0, -1),
    ],
)
def test_expected_total_rejects_negative_amounts(args: tuple[int, int, int, int]) -> None:
    """Any negative amount raises invalid_input naming nfeCheck.R1."""
    with pytest.raises(BrasilInterfaceError) as caught:
        nfe_check.expected_total(*args)
    assert caught.value.kind == ErrorKind.INVALID_INPUT
    assert caught.value.function == "nfeCheck.expectedTotal"
    assert caught.value.rule == "nfeCheck.R1"


def test_check_accepts_valid_fields() -> None:
    """Valid key, matching issuer, optional/valid recipient, and matching total yield []."""
    assert (
        nfe_check.check(nfe_check.NfeCheckInput(KEY, ISSUER, "", 10000, 500, 0, 500, 10000)) == []
    )
    assert nfe_check.check(nfe_check.NfeCheckInput(KEY, ISSUER, "   ", 10000, 0, 0, 0, 10000)) == []
    assert (
        nfe_check.check(
            nfe_check.NfeCheckInput(KEY, ISSUER, "172.868.097-25", 10000, 0, 0, 0, 10000),
        )
        == []
    )
    assert (
        nfe_check.check(nfe_check.NfeCheckInput(KEY, ISSUER, OTHER_ISSUER, 10000, 0, 0, 0, 10000))
        == []
    )


def test_check_reports_issues_in_fixed_order() -> None:
    """Returns issue codes in the order fixed by nfeCheck.R3."""
    assert nfe_check.check(
        nfe_check.NfeCheckInput(BAD_KEY, "47300005000102", "123", 10000, 0, 0, 0, 9999),
    ) == [
        "invalid_access_key",
        "invalid_issuer_cnpj",
        "invalid_recipient_document",
        "total_mismatch",
    ]
    assert nfe_check.check(
        nfe_check.NfeCheckInput(KEY, OTHER_ISSUER, "", 10000, 0, 0, 0, 10000),
    ) == ["issuer_key_mismatch"]
    assert nfe_check.check(
        nfe_check.NfeCheckInput(KEY, "47300005000101", "", -100, 0, 0, 0, -100),
    ) == ["negative_amount"]
    assert nfe_check.check(nfe_check.NfeCheckInput(KEY, ISSUER, "", 10000, 0, 0, 0, -1)) == [
        "negative_amount",
    ]


def _item(quantity: str, unit_price: str, total: int, *, tax: str = "000") -> list[str]:
    return nfe_check.check_item(
        nfe_check.NfeCheckItemInput("01012100", "5102", tax, quantity, unit_price, total),
    )


def test_check_item_accepts_valid_codes_and_total() -> None:
    """Valid NCM, CFOP, CST or CSOSN, decimal rounding, and ±R$ 0.01 tolerance yield []."""
    assert _item("2.5", "10.00", 2500) == []
    assert _item("3", "0.3333", 100, tax="102") == []
    assert _item(" 2 ", "10.00", 2001) == []
    assert _item("2", "10.00", 1999) == []
    assert _item("1", "0.005", 0) == []
    assert _item("1", "0.015", 2) == []
    assert _item("1", "0.025", 2) == []


def test_check_item_reports_issues_in_fixed_order() -> None:
    """Returns issue codes in the order fixed by nfeCheck.R4."""
    assert _item("1", "0.005", 2) == ["item_total_mismatch"]
    assert _item("1", "0.0250000001", 1) == ["item_total_mismatch"]
    assert _item("2", "10.00", 2002) == ["item_total_mismatch"]
    assert nfe_check.check_item(
        nfe_check.NfeCheckItemInput("00000000", "9999", "99", "2", "10.00", 2500),
    ) == [
        "invalid_ncm",
        "invalid_cfop",
        "invalid_tax_situation",
        "item_total_mismatch",
    ]
    for qty, price, total in [
        ("-1", "10.00", 1000),
        ("1", "-10.00", 1000),
        ("1", "10.00", -1),
        ("1.", "10.00", 1000),
        (".5", "10.00", 500),
        ("1,5", "10.00", 1500),
        ("1.23456", "1.00", 123),
        ("1", "1.01234567890", 101),
        ("100000000000", "1.00", 100),
        ("\ufeff1", "10.00", 1000),
    ]:
        assert _item(qty, price, total) == ["invalid_amount"]
    assert _item("99999999999.9999", "99999999999.9999999999", 0) == [
        "item_total_mismatch",
    ]


@pytest.mark.parametrize("value", [None, True, 2, 2.5, [], ["2"], {}])
def test_a_field_that_is_not_text_never_raises(value: object) -> None:
    """An amount is then invalid and a recipient counts as empty (C-ERR-6)."""
    not_text = cast("str", value)
    assert _item(not_text, "10.00", 2000) == ["invalid_amount"]
    assert _item("2", not_text, 2000) == ["invalid_amount"]
    header = nfe_check.NfeCheckInput(KEY, ISSUER, not_text, 10000, 0, 0, 0, 10000)
    assert nfe_check.check(header) == []


@pytest.mark.parametrize(
    ("call", "function", "rule"),
    [
        (nfe_check.check, "nfeCheck.check", "nfeCheck.R3"),
        (nfe_check.check_item, "nfeCheck.checkItem", "nfeCheck.R4"),
    ],
)
def test_a_missing_record_is_a_bad_argument(
    call: Callable[[Any], list[str]],
    function: str,
    rule: str,
) -> None:
    """Raises the library error, never another exception (C-ERR-6)."""
    with pytest.raises(BrasilInterfaceError) as caught:
        call(None)
    error = caught.value
    assert (error.kind, error.function, error.field, error.rule) == (
        ErrorKind.INVALID_ARGUMENT,
        function,
        "fields",
        rule,
    )
