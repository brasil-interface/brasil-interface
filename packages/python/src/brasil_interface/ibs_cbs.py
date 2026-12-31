# Copyright 2023-2026 Pietro Bondioli
"""Regular-regime CBS and IBS calculation per LC 214/2025 (ibsCbs.R1 to R3)."""

from dataclasses import dataclass

from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

__all__ = ["IbsCbsInput", "IbsCbsResult", "calculate", "effective_rate"]

_SCALE = 1_000_000
_MAX_RATE = 1_000_000
_RULE_R1 = "ibsCbs.R1"


@dataclass(frozen=True, slots=True)
class IbsCbsInput:
    """Input fields for `calculate` (ibsCbs.R1 to R3)."""

    base_cents: int
    cbs_rate: int
    ibs_uf_rate: int
    ibs_mun_rate: int
    reduction_rate: int


@dataclass(frozen=True, slots=True)
class IbsCbsResult:
    """Result of `calculate` (ibsCbs.R3)."""

    cbs_cents: int
    ibs_uf_cents: int
    ibs_mun_cents: int
    ibs_total_cents: int
    total_cents: int


def _is_valid_rate(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and 0 <= value <= _MAX_RATE


def _is_valid_base(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def _mul_div_half_even(a: int, b: int) -> int:
    q, r = divmod(a * b, _SCALE)
    twice = r * 2
    if twice > _SCALE or (twice == _SCALE and q % 2 != 0):
        q += 1
    return q


def effective_rate(nominal_rate: int, reduction_rate: int) -> int:
    """Compute the effective rate after reduction with HALF_EVEN rounding (ibsCbs.R1, R2)."""
    if not _is_valid_rate(nominal_rate) or not _is_valid_rate(reduction_rate):
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            "ibsCbs.effectiveRate",
            "rates must be integers between 0 and 1000000",
            rule=_RULE_R1,
        )
    return _mul_div_half_even(nominal_rate, _SCALE - reduction_rate)


def _require_input(raw: object) -> IbsCbsInput:
    if not isinstance(raw, IbsCbsInput):
        fn = "ibsCbs.calculate"
        raise bad_argument(fn, "fields", _RULE_R1, "fields must be an IbsCbsInput")
    return raw


def calculate(fields: IbsCbsInput) -> IbsCbsResult:
    """Compute CBS and IBS (UF + municipal) amounts in cents with HALF_EVEN rounding (R1 to R3)."""
    fields = _require_input(fields)
    if (
        not _is_valid_base(fields.base_cents)
        or not _is_valid_rate(fields.cbs_rate)
        or not _is_valid_rate(fields.ibs_uf_rate)
        or not _is_valid_rate(fields.ibs_mun_rate)
        or not _is_valid_rate(fields.reduction_rate)
    ):
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            "ibsCbs.calculate",
            "baseCents must be >= 0 and rates must be integers between 0 and 1000000",
            rule=_RULE_R1,
        )

    factor = _SCALE - fields.reduction_rate
    cbs_eff = _mul_div_half_even(fields.cbs_rate, factor)
    ibs_uf_eff = _mul_div_half_even(fields.ibs_uf_rate, factor)
    ibs_mun_eff = _mul_div_half_even(fields.ibs_mun_rate, factor)

    cbs_cents = _mul_div_half_even(fields.base_cents, cbs_eff)
    ibs_uf_cents = _mul_div_half_even(fields.base_cents, ibs_uf_eff)
    ibs_mun_cents = _mul_div_half_even(fields.base_cents, ibs_mun_eff)
    ibs_total_cents = ibs_uf_cents + ibs_mun_cents
    total_cents = cbs_cents + ibs_total_cents

    return IbsCbsResult(
        cbs_cents=cbs_cents,
        ibs_uf_cents=ibs_uf_cents,
        ibs_mun_cents=ibs_mun_cents,
        ibs_total_cents=ibs_total_cents,
        total_cents=total_cents,
    )
