# Copyright 2023-2026 Pietro Bondioli
"""Rent adjusted by an index, by the method of the Banco Central (rent.R1 to R8)."""

import re
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Final

from brasil_interface._normalise import bounded
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

__all__ = ["RentAdjustment", "adjust"]


@dataclass(frozen=True, slots=True)
class RentAdjustment:
    """What adjust returns: `amount` with two places, `factor` with eight."""

    amount: str
    factor: str


_FN: Final = "rent.adjust"
_AMOUNT: Final = re.compile(r"(?P<whole>[0-9]+)(?:\.(?P<cents>[0-9]{1,2}))?")
_RATE: Final = re.compile(r"(?P<sign>-?)(?P<whole>[0-9]{1,3})(?:\.(?P<places>[0-9]{1,10}))?")
_ONE: Final = 10**12  # 100%, in the unit of _rate_of
_FACTOR_PLACES: Final = 8
_LIMIT: Final = 10**14  # R8, in centavos
_MIN_MONTHS: Final = 12
_MAX_MONTHS: Final = 600
_NOT_A_LIST: Final = "monthlyRates must be a list like 0.52"
_BAD_LENGTH: Final = "monthlyRates must have 12 to 600 months"


def _rate_of(value: object) -> int | None:
    """Return a monthly change of R2 in units of 0.0000000001%, or None when it is not one."""
    match = _RATE.fullmatch(value) if isinstance(value, str) else None
    if match is None:
        return None
    places = (match.group("places") or "").ljust(10, "0")
    rate = int(match.group("sign") + match.group("whole") + places)
    return rate if rate > -_ONE else None


def _rounded(n: int, d: int) -> int:
    """Return `n / d`, rounded half up."""
    return (2 * n + d) // (2 * d)


def _decimal(units: int, places: int) -> str:
    """Return a whole number of units as a decimal with `places` places."""
    text = str(units).rjust(places + 1, "0")
    return f"{text[:-places]}.{text[-places:]}"


def _factor(monthly_rates: Sequence[str]) -> int:
    """Return the exact product of the monthly changes (R2 to R4), rounded to eight places (R5)."""
    if not isinstance(monthly_rates, (list, tuple)):
        raise bad_argument(_FN, "monthlyRates", "rent.R2", _NOT_A_LIST)
    rates: list[int] = []
    for item in monthly_rates:
        rate = _rate_of(item)
        if rate is None:
            raise bad_argument(_FN, "monthlyRates", "rent.R2", _NOT_A_LIST)
        rates.append(rate)
    if not _MIN_MONTHS <= len(rates) <= _MAX_MONTHS:
        raise bad_argument(_FN, "monthlyRates", "rent.R3", _BAD_LENGTH)
    product = 1
    for rate in rates:
        product *= _ONE + rate
    return _rounded(product * 10**_FACTOR_PLACES, _ONE ** len(rates))


def adjust(amount: str, monthly_rates: Sequence[str]) -> RentAdjustment:
    """Return the rent adjusted by the accumulated change of a price index (rent.R4 to R8).

    `amount` is the rent of today, like `"1500.00"`. `monthly_rates` is a list of the change of
    each month in percent, like `"0.52"`, from 12 to 600 months; `bcbSgs.ipca` gives them for the
    IPCA. A fall of the index lowers the rent (rent.R7). Raises `BrasilInterfaceError`:
    `invalid_argument` for bad `monthly_rates`, `invalid_input` for a bad amount, `out_of_range`
    for a rent of one trillion or more.
    """
    factor = _factor(monthly_rates)
    match = _AMOUNT.fullmatch(bounded(amount) or "")
    if match is None:
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            _FN,
            f"{_FN}: amount is not like 1234.5",
            rule="rent.R1",
        )
    today = int(match.group("whole") + (match.group("cents") or "").ljust(2, "0"))
    adjusted = _rounded(today * factor, 10**_FACTOR_PLACES)
    if today >= _LIMIT or adjusted >= _LIMIT:
        raise BrasilInterfaceError(
            ErrorKind.OUT_OF_RANGE,
            _FN,
            f"{_FN}: the rent is one trillion or more",
            rule="rent.R8",
        )
    return RentAdjustment(amount=_decimal(adjusted, 2), factor=_decimal(factor, _FACTOR_PLACES))
