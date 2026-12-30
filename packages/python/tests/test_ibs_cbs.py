# Copyright 2023-2026 Pietro Bondioli
"""Regular-regime CBS and IBS calculation (ibsCbs.R1 to R3)."""

from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, ibs_cbs
from brasil_interface.ibs_cbs import IbsCbsInput, IbsCbsResult


@pytest.mark.parametrize(
    ("nominal", "reduction", "expected"),
    [
        (9_000, 0, 9_000),
        (9_000, 600_000, 3_600),
        (3, 500_000, 2),
        (5, 500_000, 2),
        (1_000_000, 0, 1_000_000),
        (1_000_000, 1_000_000, 0),
        (0, 500_000, 0),
        (3, 333_333, 2),
        (2, 333_333, 1),
    ],
)
def test_effective_rate_rounds_half_even(nominal: int, reduction: int, expected: int) -> None:
    """HALF_EVEN rounding handles ties to even, above-half, and below-half (R2)."""
    assert ibs_cbs.effective_rate(nominal, reduction) == expected


@pytest.mark.parametrize(
    ("nominal", "reduction"),
    [
        (-1, 0),
        (0, -1),
        (1_000_001, 0),
        (0, 1_000_001),
        (cast("int", bool(1)), 0),
        (0, cast("int", bool(0))),
        (cast("int", 1.5), 0),
    ],
)
def test_effective_rate_rejects_out_of_range(nominal: int, reduction: int) -> None:
    """Rates outside 0..1000000 or non-integers raise invalid_input (R1)."""
    with pytest.raises(BrasilInterfaceError) as exc_info:
        ibs_cbs.effective_rate(nominal, reduction)
    assert exc_info.value.kind is ErrorKind.INVALID_INPUT
    assert exc_info.value.rule == "ibsCbs.R1"
    assert exc_info.value.function == "ibsCbs.effectiveRate"


def test_calculate_computes_taxes_and_totals() -> None:
    """Calculate matches the spec cases and handles large arbitrary-precision bases (R2, R3)."""
    assert ibs_cbs.calculate(IbsCbsInput(100_000, 9_000, 1_000, 0, 0)) == IbsCbsResult(
        cbs_cents=900,
        ibs_uf_cents=100,
        ibs_mun_cents=0,
        ibs_total_cents=100,
        total_cents=1_000,
    )
    assert ibs_cbs.calculate(
        IbsCbsInput(100_000, 88_000, 110_000, 67_000, 600_000),
    ) == IbsCbsResult(
        cbs_cents=3_520,
        ibs_uf_cents=4_400,
        ibs_mun_cents=2_680,
        ibs_total_cents=7_080,
        total_cents=10_600,
    )
    big_base = 10**30
    big_result = ibs_cbs.calculate(IbsCbsInput(big_base, 9_000, 1_000, 2_000, 0))
    assert big_result == IbsCbsResult(
        cbs_cents=big_base * 9_000 // 1_000_000,
        ibs_uf_cents=big_base * 1_000 // 1_000_000,
        ibs_mun_cents=big_base * 2_000 // 1_000_000,
        ibs_total_cents=big_base * 3_000 // 1_000_000,
        total_cents=big_base * 12_000 // 1_000_000,
    )


@pytest.mark.parametrize(
    ("base", "cbs", "uf", "mun", "reduction"),
    [
        (-1, 9_000, 1_000, 0, 0),
        (cast("int", bool(1)), 0, 0, 0, 0),
        (cast("int", 10.0), 0, 0, 0, 0),
        (100, -1, 0, 0, 0),
        (100, 1_000_001, 0, 0, 0),
        (100, 0, -1, 0, 0),
        (100, 0, 1_000_001, 0, 0),
        (100, 0, 0, -1, 0),
        (100, 0, 0, 1_000_001, 0),
        (100, 0, 0, 0, -1),
        (100, 0, 0, 0, 1_000_001),
    ],
)
def test_calculate_rejects_out_of_range(
    base: int,
    cbs: int,
    uf: int,
    mun: int,
    reduction: int,
) -> None:
    """Negative base or out-of-range rates raise invalid_input (R1)."""
    with pytest.raises(BrasilInterfaceError) as exc_info:
        ibs_cbs.calculate(IbsCbsInput(base, cbs, uf, mun, reduction))
    assert exc_info.value.kind is ErrorKind.INVALID_INPUT
    assert exc_info.value.rule == "ibsCbs.R1"
    assert exc_info.value.function == "ibsCbs.calculate"


def test_calculate_rejects_non_record_input() -> None:
    """Non-IbsCbsInput argument raises invalid_argument (R1)."""
    with pytest.raises(BrasilInterfaceError) as exc_info:
        ibs_cbs.calculate(cast("IbsCbsInput", "invalid"))
    assert exc_info.value.kind is ErrorKind.INVALID_ARGUMENT
    assert exc_info.value.rule == "ibsCbs.R1"
    assert exc_info.value.function == "ibsCbs.calculate"
