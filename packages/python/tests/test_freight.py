# Copyright 2023-2026 Pietro Bondioli
"""Minimum freight floor by the ANTT tables (freight.R1 to R7)."""

from dataclasses import replace
from typing import TYPE_CHECKING, cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, freight
from brasil_interface.freight import FreightInput, FreightResult

if TYPE_CHECKING:
    from collections.abc import Callable

TRIP = FreightInput(
    date="2026-10-15",
    table="A",
    cargo="granel_solido",
    axles=7,
    distance_km="300",
)


def test_gives_the_floor_and_the_coefficients_used() -> None:
    """The formula and the table in force (R3, R6)."""
    assert freight.calculate(TRIP) == FreightResult(
        floor="3289.82",
        ccd="8.2316",
        cc="820.34",
        axles=7,
        act="Portaria SUROC nº 22/2026",
        valid_from="2026-09-30",
        valid_until="2027-01-20",
    )


def test_adds_92_percent_of_the_distance_cost_of_an_empty_return() -> None:
    """The empty return is paid only when it is given (R6)."""
    assert freight.calculate(replace(TRIP, empty_return_km="300")).floor == "5561.74"
    assert freight.calculate(replace(TRIP, empty_return_km="0")).floor == "3289.82"


def test_rounds_a_tie_up() -> None:
    """30 km x 5.2555 + 552.24 = 709.905 (R7)."""
    assert freight.calculate(replace(TRIP, axles=3, distance_km="30")).floor == "709.91"


@pytest.mark.parametrize(("axles", "column"), [(2, 2), (7, 7), (8, 7), (9, 9), (10, 9), (12, 9)])
def test_uses_the_nearest_axle_column(axles: int, column: int) -> None:
    """A count with no column uses the next lower one (R4)."""
    assert freight.calculate(replace(TRIP, axles=axles)).axles == column


@pytest.mark.parametrize(
    ("trip", "column"),
    [(replace(TRIP, table="B", axles=3), 4), (replace(TRIP, cargo="carga_granel_pressurizada"), 6)],
)
def test_uses_a_filled_cell_for_a_blank_one(trip: freight.FreightInput, column: int) -> None:
    """R4: the next lower filled column, or the next higher one."""
    assert freight.calculate(trip).axles == column


@pytest.mark.parametrize(
    ("bad", "kind", "rule", "field"),
    [
        (replace(TRIP, date="2026-02-30"), "invalid_input", "freight.R1", None),
        (replace(TRIP, distance_km="0"), "invalid_argument", "freight.R2", "distanceKm"),
        (
            replace(TRIP, distance_km=cast("str", 300)),
            "invalid_argument",
            "freight.R2",
            "distanceKm",
        ),
        (replace(TRIP, distance_km="300\n"), "invalid_argument", "freight.R2", "distanceKm"),
        (replace(TRIP, empty_return_km="-1"), "invalid_argument", "freight.R2", "emptyReturnKm"),
        (replace(TRIP, empty_return_km=""), "invalid_argument", "freight.R2", "emptyReturnKm"),
        (replace(TRIP, date="2026-09-29"), "out_of_range", "freight.R3", None),
        (replace(TRIP, date="2027-01-21"), "out_of_range", "freight.R3", None),
        (replace(TRIP, axles=1), "invalid_argument", "freight.R4", "axles"),
        (replace(TRIP, axles=cast("int", 2.5)), "invalid_argument", "freight.R4", "axles"),
        (replace(TRIP, table="E"), "invalid_argument", "freight.R5", "table"),
        (replace(TRIP, cargo="madeira"), "invalid_argument", "freight.R5", "cargo"),
        (cast("FreightInput", None), "invalid_argument", "freight.R1", "fields"),
        (cast("FreightInput", "trip"), "invalid_argument", "freight.R1", "fields"),
        (cast("FreightInput", []), "invalid_argument", "freight.R1", "fields"),
    ],
)
def test_refuses_a_bad_trip(bad: FreightInput, kind: str, rule: str, field: str | None) -> None:
    """Each error has the kind, the rule and the field of the spec (R1 to R5)."""
    with pytest.raises(BrasilInterfaceError) as caught:
        freight.calculate(bad)
    error = caught.value
    assert (error.kind, error.rule, error.field) == (ErrorKind(kind), rule, field)
    assert error.function == "freight.calculate"


def test_an_unknown_field_is_a_type_error() -> None:
    """The record is a dataclass, so Python refuses the name before the function runs (C-OPT-2)."""
    build = cast("Callable[..., FreightInput]", FreightInput)
    with pytest.raises(TypeError, match="axels"):
        build(date="2026-10-15", table="A", cargo="neogranel", axles=7, distance_km="300", axels=7)
