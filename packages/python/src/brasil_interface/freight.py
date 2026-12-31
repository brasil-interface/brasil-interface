# Copyright 2023-2026 Pietro Bondioli
"""Minimum price of a full-load truck trip, by the ANTT tables (freight.R1 to R7)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface._data_freight_freight import FREIGHT_FREIGHT, FreightFreightRow
from brasil_interface._isodate import parse_day
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

__all__ = ["FreightInput", "FreightResult", "calculate"]


@dataclass(frozen=True, slots=True)
class FreightInput:
    """A trip for `calculate`.

    `date` is the day of the trip, `YYYY-MM-DD`. `table` is the ANTT table, `A` to `D`, and `cargo`
    the cargo type, like `granel_solido` (freight.R5). `axles` counts every axle of the vehicle
    combination (freight.R4). The distances are like `"300"` or `"123.4"`; `empty_return_km` is
    given only when the payment of the empty return is due.
    """

    date: str
    table: str
    cargo: str
    axles: int
    distance_km: str
    empty_return_km: str | None = None


@dataclass(frozen=True, slots=True)
class FreightResult:
    """What `calculate` returns.

    `floor` is the minimum freight floor in reais. `ccd` (reais per kilometre) and `cc` (reais) are
    the coefficients used. `axles` is the column used, which can differ from the count asked
    (freight.R4). `act` is the official act of the table, in force from `valid_from` to
    `valid_until`.
    """

    floor: str
    ccd: str
    cc: str
    axles: int
    act: str
    valid_from: str
    valid_until: str


_FN: Final = "freight.calculate"
_DISTANCE: Final = re.compile(r"(?P<whole>[0-9]{1,6})(?:\.(?P<places>[0-9]{1,3}))?")
_CENT: Final = 10**7  # one cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01
_MIN_AXLES: Final = 2


def _require_input(raw: object) -> FreightInput:
    if not isinstance(raw, FreightInput):
        raise bad_argument(_FN, "fields", "freight.R1", "fields must be a FreightInput")
    return raw


def _metres_of(value: object) -> int | None:
    """Return a distance in metres (R2), or None when it is not one."""
    match = _DISTANCE.fullmatch(value) if isinstance(value, str) else None
    if match is None:
        return None
    return int(match.group("whole") + (match.group("places") or "").ljust(3, "0"))


def _row_for(fields: FreightInput) -> FreightFreightRow:
    """Return the coefficients in force on the day for the vehicle and the cargo (R3 to R5)."""
    in_force = [r for r in FREIGHT_FREIGHT if r.valid_from <= fields.date <= r.valid_until]
    if not in_force:
        raise BrasilInterfaceError(
            ErrorKind.OUT_OF_RANGE,
            _FN,
            f"{_FN}: no official table for this date in this version",
            rule="freight.R3",
        )
    axles = fields.axles
    if type(axles) is not int or axles < _MIN_AXLES:
        raise bad_argument(_FN, "axles", "freight.R4", "axles must be a whole number, 2 or more")
    of_table = [r for r in in_force if r.table == fields.table]
    if not of_table:
        raise bad_argument(_FN, "table", "freight.R5", "table must be A, B, C or D")
    of_cargo = [r for r in of_table if r.cargo == fields.cargo]
    if not of_cargo:
        raise bad_argument(_FN, "cargo", "freight.R5", "unknown cargo type")
    # From fewer to more axles: the last column up to the count asked, or else the first one (R4).
    return next((r for r in reversed(of_cargo) if int(r.axles) <= axles), of_cargo[0])


def calculate(fields: FreightInput) -> FreightResult:
    """Return the minimum price of a full-load truck trip, by the ANTT table of the day (R3, R6).

    The toll is not part of it and is paid on top. Raises `BrasilInterfaceError`: `invalid_input`
    for a bad `date`, `out_of_range` for a day with no official table in this version,
    `invalid_argument` for any other bad field.
    """
    trip = _require_input(fields)
    if parse_day(trip.date) is None:
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            _FN,
            f"{_FN}: date is not a real YYYY-MM-DD day",
            rule="freight.R1",
        )
    loaded = _metres_of(trip.distance_km)
    if not loaded:
        msg = "distanceKm must be above zero, like 123.4"
        raise bad_argument(_FN, "distanceKm", "freight.R2", msg)
    empty = 0 if trip.empty_return_km is None else _metres_of(trip.empty_return_km)
    if empty is None:
        raise bad_argument(_FN, "emptyReturnKm", "freight.R2", "emptyReturnKm must be like 123.4")
    row = _row_for(trip)
    per_km = int(row.ccd.replace(".", ""))
    total = (loaded * 100 + empty * 92) * per_km + int(row.cc.replace(".", "")) * _CENT
    reais, cents = divmod((total + _CENT // 2) // _CENT, 100)
    return FreightResult(
        floor=f"{reais}.{cents:02}",
        ccd=row.ccd,
        cc=row.cc,
        axles=int(row.axles),
        act=row.act,
        valid_from=row.valid_from,
        valid_until=row.valid_until,
    )
