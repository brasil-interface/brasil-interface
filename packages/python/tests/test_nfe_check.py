# Copyright 2023-2026 Pietro Bondioli
"""Pre-send NF-e field checker (nfeCheck.R1 to nfeCheck.R4)."""

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, nfe_check

KEY = "35260747300005000101550010000000011000000013"
BAD_KEY = "35260747300005000101550010000000011000000014"
ISSUER = "47.300.005/0001-01"
OTHER_ISSUER = "11.222.333/0001-81"


def test_expected_total_computes_w16_formula() -> None:
    """Computes vProd - vDesc - vICMSDeson + additions in cents."""
    assert nfe_check.expected_total(10000, 500, 200, 1700) == 11000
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
    assert nfe_check.check(KEY, ISSUER, "", 10000, 500, 0, 500, 10000) == []
    assert nfe_check.check(KEY, ISSUER, "   ", 10000, 0, 0, 0, 10000) == []
    assert nfe_check.check(KEY, ISSUER, "172.868.097-25", 10000, 0, 0, 0, 10000) == []
    assert nfe_check.check(KEY, ISSUER, OTHER_ISSUER, 10000, 0, 0, 0, 10000) == []


def test_check_reports_issues_in_fixed_order() -> None:
    """Returns issue codes in the order fixed by nfeCheck.R3."""
    assert nfe_check.check(BAD_KEY, "47300005000102", "123", 10000, 0, 0, 0, 9999) == [
        "invalid_access_key",
        "invalid_issuer_cnpj",
        "invalid_recipient_document",
        "total_mismatch",
    ]
    assert nfe_check.check(KEY, OTHER_ISSUER, "", 10000, 0, 0, 0, 10000) == [
        "issuer_key_mismatch"
    ]
    assert nfe_check.check(KEY, "47300005000101", "", -100, 0, 0, 0, -100) == [
        "negative_amount"
    ]
    assert nfe_check.check(KEY, ISSUER, "", 10000, 0, 0, 0, -1) == [
        "negative_amount"
    ]


def test_check_item_accepts_valid_codes_and_total() -> None:
    """Valid NCM, CFOP, CST or CSOSN, decimal rounding, and ±R$ 0.01 tolerance yield []."""
    assert nfe_check.check_item("01012100", "5102", "000", "2.5", "10.00", 2500) == []
    assert nfe_check.check_item("01012100", "5102", "102", "3", "0.3333", 100) == []
    assert nfe_check.check_item("01012100", "5102", "000", " 2 ", "10.00", 2001) == []
    assert nfe_check.check_item("01012100", "5102", "000", "2", "10.00", 1999) == []
    assert nfe_check.check_item("01012100", "5102", "000", "1", "0.005", 0) == []
    assert nfe_check.check_item("01012100", "5102", "000", "1", "0.015", 2) == []
    assert nfe_check.check_item("01012100", "5102", "000", "1", "0.025", 2) == []


def test_check_item_reports_issues_in_fixed_order() -> None:
    """Returns issue codes in the order fixed by nfeCheck.R4."""
    assert nfe_check.check_item("01012100", "5102", "000", "1", "0.005", 2) == [
        "item_total_mismatch"
    ]
    assert nfe_check.check_item("01012100", "5102", "000", "1", "0.0250000001", 1) == [
        "item_total_mismatch"
    ]
    assert nfe_check.check_item("01012100", "5102", "000", "2", "10.00", 2002) == [
        "item_total_mismatch"
    ]
    assert nfe_check.check_item("00000000", "9999", "99", "2", "10.00", 2500) == [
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
        assert nfe_check.check_item("01012100", "5102", "000", qty, price, total) == [
            "negative_amount"
        ]
    assert nfe_check.check_item(
        "01012100", "5102", "000", "99999999999.9999", "99999999999.9999999999", 0
    ) == ["item_total_mismatch"]
