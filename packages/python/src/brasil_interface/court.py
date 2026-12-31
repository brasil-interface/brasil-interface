# Copyright 2023-2026 Pietro Bondioli
"""Court: the 107 J.TR court codes of the CNJ case number, with name and acronym (court.R1-R7)."""

import builtins
import re
from dataclasses import dataclass
from typing import Final

from brasil_interface._data_court_court import COURT_COURT, CourtCourtRow
from brasil_interface._normalise import Shape, canonical

__all__ = ["CourtInfo", "get", "is_valid", "list"]


@dataclass(frozen=True, slots=True)
class CourtInfo:
    """A court or body (court.R6): `J` is `branch`, `TR` is `court`, and `code` is both."""

    code: str
    branch: str
    court: str
    acronym: str
    name: str


_SHAPE: Final = Shape(separators=".- ", pattern=re.compile(r"[0-9]{3}"), rule="court.R4")
_BY_CODE: Final = {row.code: row for row in COURT_COURT}


def _info(row: CourtCourtRow) -> CourtInfo:
    """Return the record of a generated row."""
    return CourtInfo(row.code, row.branch, row.court, row.acronym, row.name)


def is_valid(value: str) -> bool:
    """Return whether `value` is one of the 107 codes, after R4 (R5). Never raises."""
    return get(value) is not None


def get(value: str) -> CourtInfo | None:
    """Return the court of a `J.TR` code, or None when it is not in the table (R6, C-NULL-1)."""
    code = canonical(value, _SHAPE)
    row = None if code is None else _BY_CODE.get(code)
    return None if row is None else _info(row)


def list() -> builtins.list[CourtInfo]:
    """Return the 107 courts and bodies, in ascending code order (R7)."""
    return [_info(row) for row in COURT_COURT]
