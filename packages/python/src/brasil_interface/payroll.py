# Copyright 2023-2026 Pietro Bondioli
"""Monthly payroll calculations: employee INSS, withheld IRRF, and employer FGTS."""

import re
from dataclasses import dataclass
from typing import Final, cast

from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

__all__ = [
    "FgtsInput",
    "FgtsResult",
    "InssInput",
    "InssResult",
    "IrpfInput",
    "IrpfResult",
    "SalaryInput",
    "SalaryResult",
    "calculate_fgts",
    "calculate_inss",
    "calculate_irpf",
    "calculate_salary",
]

_DECIMAL_RE: Final = re.compile(r"(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?")
_MONTH_RE: Final = re.compile(r"[0-9]{4}-(0[1-9]|1[0-2])")
_FGTS_ACT: Final = "Lei nº 8.036/1990, art. 15"
_FGTS_STANDARD_RATE: Final = 8
_FGTS_APPRENTICE_RATE: Final = 2
_BPS_SCALE: Final = 10000


@dataclass(frozen=True, slots=True)
class InssInput:
    """Input for `calculate_inss`."""

    gross_salary: str
    month: str


@dataclass(frozen=True, slots=True)
class InssResult:
    """Result of `calculate_inss`."""

    contribution: str
    contribution_base: str
    ceiling: str
    effective_rate: str
    act: str


@dataclass(frozen=True, slots=True)
class IrpfInput:
    """Input for `calculate_irpf`."""

    gross_salary: str
    month: str
    inss: str | None = None
    dependents: int | None = None
    alimony: str | None = None
    other_deductions: str | None = None


@dataclass(frozen=True, slots=True)
class IrpfResult:
    """Result of `calculate_irpf`."""

    tax: str
    tax_before_reduction: str
    reduction: str
    taxable_base: str
    deduction_used: str
    used_simplified: bool
    act: str


@dataclass(frozen=True, slots=True)
class FgtsInput:
    """Input for `calculate_fgts`."""

    gross_salary: str
    category: str | None = None


@dataclass(frozen=True, slots=True)
class FgtsResult:
    """Result of `calculate_fgts`."""

    deposit: str
    rate: str
    act: str


@dataclass(frozen=True, slots=True)
class SalaryInput:
    """Input for `calculate_salary`."""

    gross_salary: str
    month: str
    dependents: int | None = None
    alimony: str | None = None
    other_deductions: str | None = None
    fgts_category: str | None = None


@dataclass(frozen=True, slots=True)
class SalaryResult:
    """Result of `calculate_salary`."""

    gross_salary: str
    inss: str
    irpf: str
    net_salary: str
    fgts: str


@dataclass(frozen=True, slots=True)
class _InssTable:
    valid_from: str
    valid_until: str
    act: str
    ceiling: int
    # Each tuple is (lo_cents, hi_cents, rate_bps * 10; e.g. 7.5% = 750).
    brackets: tuple[tuple[int, int, int], ...]


@dataclass(frozen=True, slots=True)
class _IrpfTable:
    valid_from: str
    valid_until: str
    act: str
    dependent_deduction: int
    simplified_discount: int
    # Bounded brackets: (up_to_cents, rate_bps * 10, parcel_cents).
    brackets: tuple[tuple[int, int, int], ...]
    top_rate_bps: int
    top_parcel: int
    reduction_zero_up_to: int
    reduction_max: int
    reduction_fade_up_to: int
    reduction_intercept: int
    reduction_slope_num: int
    reduction_slope_den: int


_INSS_TABLES: Final[tuple[_InssTable, ...]] = (
    _InssTable(
        valid_from="2026-01",
        valid_until="2026-12",
        act="Portaria Interministerial MPS/MF nº 13/2026",
        ceiling=847555,
        brackets=(
            (0, 162100, 750),
            (162100, 290284, 900),
            (290284, 435427, 1200),
            (435427, 847555, 1400),
        ),
    ),
)

_IRPF_TABLES: Final[tuple[_IrpfTable, ...]] = (
    _IrpfTable(
        valid_from="2026-01",
        valid_until="2026-12",
        act="Lei nº 15.191/2025; Lei nº 15.270/2025",
        dependent_deduction=18959,
        simplified_discount=60720,
        brackets=(
            (242880, 0, 0),
            (282665, 750, 18216),
            (375105, 1500, 39416),
            (466468, 2250, 67549),
        ),
        top_rate_bps=2750,
        top_parcel=90873,
        reduction_zero_up_to=500000,
        reduction_max=31289,
        reduction_fade_up_to=735000,
        reduction_intercept=97862,
        reduction_slope_num=133145,
        reduction_slope_den=1000000,
    ),
)


def _parse_cents(fn: str, field: str, value: object) -> int:
    if not isinstance(value, str) or _DECIMAL_RE.fullmatch(value) is None:
        msg = f"{field} must be a non-negative decimal with at most 2 decimal places"
        raise bad_argument(fn, field, "payroll.R1", msg)
    int_part, _, frac_part = value.partition(".")
    return int(int_part) * 100 + int(frac_part.ljust(2, "0"))


def _format_cents(cents: int) -> str:
    return f"{cents // 100}.{cents % 100:02d}"


def _div_half_up(num: int, den: int) -> int:
    return (num + den // 2) // den


def _parse_month(fn: str, value: object) -> str:
    if not isinstance(value, str) or _MONTH_RE.fullmatch(value) is None:
        raise bad_argument(fn, "month", "payroll.R2", "month must be in YYYY-MM format")
    return value


def _parse_dependents(fn: str, value: object) -> int:
    if value is None:
        return 0
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        msg = "dependents must be a non-negative integer"
        raise bad_argument(fn, "dependents", "payroll.R5", msg)
    return value


def _find_inss_table(fn: str, month: str) -> _InssTable:
    for table in _INSS_TABLES:
        if table.valid_from <= month <= table.valid_until:
            return table
    msg = f"no official INSS table for month {month}"
    raise BrasilInterfaceError(ErrorKind.OUT_OF_RANGE, fn, msg, rule="payroll.R3")


def _find_irpf_table(fn: str, month: str) -> _IrpfTable:
    for table in _IRPF_TABLES:
        if table.valid_from <= month <= table.valid_until:
            return table
    msg = f"no official IRPF table for month {month}"
    raise BrasilInterfaceError(ErrorKind.OUT_OF_RANGE, fn, msg, rule="payroll.R3")


def _compute_inss_cents(gross_cents: int, table: _InssTable) -> tuple[int, int]:
    base = min(gross_cents, table.ceiling)
    total = 0
    for lo, hi, rate_bps in table.brackets:
        if base > lo:
            slice_cents = min(base, hi) - lo
            total += (slice_cents * rate_bps) // _BPS_SCALE
    return total, base


def _compute_tax_before_reduction(taxable_base: int, table: _IrpfTable) -> int:
    for up_to, rate_bps, parcel in table.brackets:
        if taxable_base <= up_to:
            return max(_div_half_up(taxable_base * rate_bps, _BPS_SCALE) - parcel, 0)
    return max(_div_half_up(taxable_base * table.top_rate_bps, _BPS_SCALE) - table.top_parcel, 0)


def _parse_fgts_category(fn: str, field: str, value: object) -> str:
    if value is None:
        return "standard"
    if not isinstance(value, str) or value not in ("standard", "apprentice"):
        msg = f"{field} must be 'standard' or 'apprentice'"
        raise bad_argument(fn, field, "payroll.R6", msg)
    return value


def _compute_fgts(gross: int, category: str) -> tuple[int, int]:
    rate_pct = _FGTS_APPRENTICE_RATE if category == "apprentice" else _FGTS_STANDARD_RATE
    return (gross * rate_pct) // 100, rate_pct * 100


def _parse_irpf_deductions(
    fn: str,
    dependents: object,
    alimony: object,
    other_deductions: object,
) -> tuple[int, int, int]:
    deps = _parse_dependents(fn, dependents)
    alim = 0 if alimony is None else _parse_cents(fn, "alimony", alimony)
    other = 0 if other_deductions is None else _parse_cents(fn, "otherDeductions", other_deductions)
    return deps, alim, other


def _compute_irpf(gross: int, legal_deductions: int, table: _IrpfTable) -> tuple[int, IrpfResult]:
    used_simplified = table.simplified_discount > legal_deductions
    deduction_used = table.simplified_discount if used_simplified else legal_deductions
    taxable_base = max(gross - deduction_used, 0)

    tax_before = _compute_tax_before_reduction(taxable_base, table)
    reduction = 0
    if gross <= table.reduction_zero_up_to:
        reduction = min(tax_before, table.reduction_max)
    elif gross <= table.reduction_fade_up_to:
        num = (
            table.reduction_intercept * table.reduction_slope_den
            - gross * table.reduction_slope_num
        )
        raw_reduction = _div_half_up(max(num, 0), table.reduction_slope_den)
        reduction = min(tax_before, raw_reduction)

    tax = tax_before - reduction
    result = IrpfResult(
        tax=_format_cents(tax),
        tax_before_reduction=_format_cents(tax_before),
        reduction=_format_cents(reduction),
        taxable_base=_format_cents(taxable_base),
        deduction_used=_format_cents(deduction_used),
        used_simplified=used_simplified,
        act=table.act,
    )
    return tax, result


def calculate_inss(data: InssInput) -> InssResult:
    """Compute the progressive employee INSS contribution for a reference month."""
    fn = "payroll.calculateInss"
    if not isinstance(cast("object", data), InssInput):
        raise bad_argument(fn, "fields", "payroll.R1", "fields must be a record")
    gross = _parse_cents(fn, "grossSalary", data.gross_salary)
    month = _parse_month(fn, data.month)
    table = _find_inss_table(fn, month)
    contribution, base = _compute_inss_cents(gross, table)
    effective_rate = 0 if gross == 0 else _div_half_up(contribution * _BPS_SCALE, gross)
    return InssResult(
        contribution=_format_cents(contribution),
        contribution_base=_format_cents(base),
        ceiling=_format_cents(table.ceiling),
        effective_rate=_format_cents(effective_rate),
        act=table.act,
    )


def calculate_irpf(data: IrpfInput) -> IrpfResult:
    """Compute monthly withheld IRRF income tax with simplified discount and 2026 reduction."""
    fn = "payroll.calculateIrpf"
    if not isinstance(cast("object", data), IrpfInput):
        raise bad_argument(fn, "fields", "payroll.R1", "fields must be a record")
    gross = _parse_cents(fn, "grossSalary", data.gross_salary)
    month = _parse_month(fn, data.month)
    inss = None if data.inss is None else _parse_cents(fn, "inss", data.inss)
    dependents, alimony, other_deductions = _parse_irpf_deductions(
        fn,
        data.dependents,
        data.alimony,
        data.other_deductions,
    )
    inss_cents = (
        _compute_inss_cents(gross, _find_inss_table(fn, month))[0] if inss is None else inss
    )
    table = _find_irpf_table(fn, month)
    legal_deductions = (
        inss_cents + dependents * table.dependent_deduction + alimony + other_deductions
    )
    return _compute_irpf(gross, legal_deductions, table)[1]


def calculate_fgts(data: FgtsInput) -> FgtsResult:
    """Compute the monthly employer FGTS deposit (8% standard or 2% apprentice)."""
    fn = "payroll.calculateFgts"
    if not isinstance(cast("object", data), FgtsInput):
        raise bad_argument(fn, "fields", "payroll.R1", "fields must be a record")
    gross = _parse_cents(fn, "grossSalary", data.gross_salary)
    category = _parse_fgts_category(fn, "category", data.category)
    deposit, rate = _compute_fgts(gross, category)
    return FgtsResult(
        deposit=_format_cents(deposit),
        rate=_format_cents(rate),
        act=_FGTS_ACT,
    )


def calculate_salary(data: SalaryInput) -> SalaryResult:
    """Compute INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary."""
    fn = "payroll.calculateSalary"
    if not isinstance(cast("object", data), SalaryInput):
        raise bad_argument(fn, "fields", "payroll.R1", "fields must be a record")
    gross = _parse_cents(fn, "grossSalary", data.gross_salary)
    month = _parse_month(fn, data.month)
    dependents, alimony, other_deductions = _parse_irpf_deductions(
        fn,
        data.dependents,
        data.alimony,
        data.other_deductions,
    )
    category = _parse_fgts_category(fn, "fgtsCategory", data.fgts_category)
    inss_cents, _ = _compute_inss_cents(gross, _find_inss_table(fn, month))
    irpf_table = _find_irpf_table(fn, month)
    legal_deductions = (
        inss_cents + dependents * irpf_table.dependent_deduction + alimony + other_deductions
    )
    irpf_cents = _compute_irpf(gross, legal_deductions, irpf_table)[0]
    fgts_cents, _ = _compute_fgts(gross, category)
    return SalaryResult(
        gross_salary=_format_cents(gross),
        inss=_format_cents(inss_cents),
        irpf=_format_cents(irpf_cents),
        net_salary=_format_cents(gross - inss_cents - irpf_cents),
        fgts=_format_cents(fgts_cents),
    )
