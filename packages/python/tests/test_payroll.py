# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for payroll calculations (INSS, IRRF, FGTS, salary)."""

from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, payroll


def test_calculate_inss_brackets_and_ceiling() -> None:
    """Progressive INSS matches official 2026 brackets and caps at ceiling."""
    zero = payroll.calculate_inss(payroll.InssInput(gross_salary="0.00", month="2026-06"))
    assert zero == payroll.InssResult(
        contribution="0.00",
        contribution_base="0.00",
        ceiling="8475.55",
        effective_rate="0.00",
        act="Portaria Interministerial MPS/MF nº 13/2026",
    )

    floor = payroll.calculate_inss(payroll.InssInput(gross_salary="1621", month="2026-01"))
    assert floor.contribution == "121.57"
    assert floor.effective_rate == "7.50"

    mid = payroll.calculate_inss(payroll.InssInput(gross_salary="6000.00", month="2026-06"))
    assert mid.contribution == "641.50"
    assert mid.effective_rate == "10.69"

    above = payroll.calculate_inss(payroll.InssInput(gross_salary="10000.00", month="2026-12"))
    assert above.contribution == "988.07"
    assert above.contribution_base == "8475.55"
    assert above.effective_rate == "9.88"


def test_calculate_inss_errors() -> None:
    """Invalid input types, amounts, months, and unsupported periods raise expected errors."""
    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_inss(cast("payroll.InssInput", "bad"))
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT

    for bad_salary in ("-1.00", "10.123", "1000000000000000.00", "abc", "10.00\n"):
        with pytest.raises(BrasilInterfaceError) as caught:
            payroll.calculate_inss(payroll.InssInput(gross_salary=bad_salary, month="2026-06"))
        assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
        assert caught.value.rule == "payroll.R1"

    for bad_month in ("2026-00", "2026-13", "2026-6", "2026-06\n"):
        with pytest.raises(BrasilInterfaceError) as caught:
            payroll.calculate_inss(payroll.InssInput(gross_salary="5000.00", month=bad_month))
        assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
        assert caught.value.rule == "payroll.R2"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_inss(payroll.InssInput(gross_salary="5000.00", month="2027-01"))
    assert caught.value.kind is ErrorKind.OUT_OF_RANGE
    assert caught.value.rule == "payroll.R3"


def test_calculate_irpf_deductions_and_reduction() -> None:
    """IRRF picks the larger deduction and applies Lei 15.270/2025 reduction across ranges."""
    exempt = payroll.calculate_irpf(payroll.IrpfInput(gross_salary="5000.00", month="2026-06"))
    assert exempt == payroll.IrpfResult(
        tax="0.00",
        tax_before_reduction="312.89",
        reduction="312.89",
        taxable_base="4392.80",
        deduction_used="607.20",
        used_simplified=True,
        act="Lei nº 15.191/2025; Lei nº 15.270/2025",
    )

    fade = payroll.calculate_irpf(payroll.IrpfInput(gross_salary="6000.00", month="2026-06"))
    assert fade.tax == "385.11"
    assert fade.tax_before_reduction == "564.86"
    assert fade.reduction == "179.75"
    assert fade.taxable_base == "5358.50"
    assert fade.deduction_used == "641.50"
    assert fade.used_simplified is False

    fade_rounding = payroll.calculate_irpf(
        payroll.IrpfInput(gross_salary="7000.00", month="2026-06"),
    )
    assert fade_rounding.reduction == "46.61"

    high = payroll.calculate_irpf(payroll.IrpfInput(gross_salary="10000.00", month="2026-06"))
    assert high.tax == "1569.55"
    assert high.reduction == "0.00"
    assert high.used_simplified is False

    custom = payroll.calculate_irpf(
        payroll.IrpfInput(
            gross_salary="3500.00",
            month="2026-06",
            inss="300.00",
            dependents=2,
            alimony="100.00",
            other_deductions="50.00",
        ),
    )
    assert custom.deduction_used == "829.18"
    assert custom.used_simplified is False
    assert custom.taxable_base == "2670.82"
    assert custom.tax == "0.00"


def test_calculate_irpf_errors() -> None:
    """IRRF validates input record, dependents, optional decimals, and table coverage."""
    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_irpf(cast("payroll.IrpfInput", "bad"))
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT

    for bad_dep in (-1, True, "1"):
        with pytest.raises(BrasilInterfaceError) as caught:
            payroll.calculate_irpf(
                payroll.IrpfInput(
                    gross_salary="5000.00",
                    month="2026-06",
                    dependents=cast("int", bad_dep),
                ),
            )
        assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
        assert caught.value.rule == "payroll.R5"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_irpf(
            payroll.IrpfInput(gross_salary="5000.00", month="2027-01", inss="500.00"),
        )
    assert caught.value.kind is ErrorKind.OUT_OF_RANGE
    assert caught.value.rule == "payroll.R3"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_irpf(
            payroll.IrpfInput(gross_salary="5000.00", month="2027-01", dependents=-1),
        )
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.rule == "payroll.R5"
    assert caught.value.field == "dependents"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_irpf(
            payroll.IrpfInput(gross_salary="5000.00", month="2027-01", alimony="bad"),
        )
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.rule == "payroll.R1"
    assert caught.value.field == "alimony"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_irpf(
            payroll.IrpfInput(gross_salary="5000.00", month="2027-01", other_deductions="bad"),
        )
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.rule == "payroll.R1"
    assert caught.value.field == "otherDeductions"


def test_calculate_fgts_and_errors() -> None:
    """FGTS computes 8% standard and 2% apprentice deposits, rejecting unknown categories."""
    std = payroll.calculate_fgts(payroll.FgtsInput(gross_salary="6000.00"))
    assert std == payroll.FgtsResult(
        deposit="480.00",
        rate="8.00",
        act="Lei nº 8.036/1990, art. 15",
    )

    app = payroll.calculate_fgts(payroll.FgtsInput(gross_salary="1621.00", category="apprentice"))
    assert app.deposit == "32.42"
    assert app.rate == "2.00"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_fgts(cast("payroll.FgtsInput", "bad"))
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT

    for bad_category in ("unknown", ["standard"], {"category": "standard"}):
        with pytest.raises(BrasilInterfaceError) as caught:
            payroll.calculate_fgts(
                payroll.FgtsInput(gross_salary="1621.00", category=cast("str", bad_category)),
            )
        assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
        assert caught.value.rule == "payroll.R6"
        assert caught.value.field == "category"


def test_calculate_salary_and_errors() -> None:
    """Combined salary calculation matches component outputs and validates input record."""
    res = payroll.calculate_salary(payroll.SalaryInput(gross_salary="6000.00", month="2026-06"))
    assert res == payroll.SalaryResult(
        gross_salary="6000.00",
        inss="641.50",
        irpf="385.11",
        net_salary="4973.39",
        fgts="480.00",
    )

    with_opts = payroll.calculate_salary(
        payroll.SalaryInput(
            gross_salary="5000.00",
            month="2026-06",
            dependents=1,
            alimony="200.00",
            other_deductions="50.00",
            fgts_category="apprentice",
        ),
    )
    assert with_opts.fgts == "100.00"
    assert with_opts.irpf == "0.00"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_salary(cast("payroll.SalaryInput", "bad"))
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.function == "payroll.calculateSalary"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_salary(
            payroll.SalaryInput(gross_salary="5000.00", month="2026-06", fgts_category="bad"),
        )
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.function == "payroll.calculateSalary"
    assert caught.value.field == "fgtsCategory"
    assert caught.value.rule == "payroll.R6"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_salary(
            payroll.SalaryInput(gross_salary="5000.00", month="2026-06", dependents=-1),
        )
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.function == "payroll.calculateSalary"
    assert caught.value.field == "dependents"
    assert caught.value.rule == "payroll.R5"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_salary(
            payroll.SalaryInput(gross_salary="5000.00", month="2026-06", alimony="bad"),
        )
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.function == "payroll.calculateSalary"
    assert caught.value.field == "alimony"
    assert caught.value.rule == "payroll.R1"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_salary(
            payroll.SalaryInput(gross_salary="5000.00", month="2026-06", other_deductions="bad"),
        )
    assert caught.value.kind is ErrorKind.INVALID_ARGUMENT
    assert caught.value.function == "payroll.calculateSalary"
    assert caught.value.field == "otherDeductions"
    assert caught.value.rule == "payroll.R1"

    with pytest.raises(BrasilInterfaceError) as caught:
        payroll.calculate_salary(payroll.SalaryInput(gross_salary="5000.00", month="2027-01"))
    assert caught.value.kind is ErrorKind.OUT_OF_RANGE
    assert caught.value.function == "payroll.calculateSalary"
    assert caught.value.rule == "payroll.R3"
