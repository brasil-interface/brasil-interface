# Copyright 2023-2026 Pietro Bondioli
"""CNES health facility types: 39 two-digit codes (cnesType.R1 to R4)."""

import builtins
import re
from dataclasses import dataclass
from typing import Final

from brasil_interface._data_cnes_type_cnes_type import CNES_TYPE_CNES_TYPE
from brasil_interface._normalise import Shape, canonical

__all__ = ["CnesTypeInfo", "get", "is_valid", "list"]


@dataclass(frozen=True, slots=True)
class CnesTypeInfo:
    """The record of a CNES facility type code (cnesType.R3): code and verbatim description."""

    code: str
    description: str


# C-NORM-3: no separators. 1 or 2 ASCII digits remain; 1 digit is zero-padded to 2 (R1).
_SHAPE: Final = Shape(separators="", pattern=re.compile(r"[0-9]{1,2}"), rule="cnesType.R1")
_BY_CODE: Final = {row.code: row for row in CNES_TYPE_CNES_TYPE}


def is_valid(value: str) -> bool:
    """Return whether `value` is one of the 39 CNES facility type codes, after R1 (R2)."""
    return get(value) is not None


def get(value: str) -> CnesTypeInfo | None:
    """Return the record of a code, or None if it is not one of the 39 codes (R3, C-NULL-1)."""
    s = canonical(value, _SHAPE)
    row = None if s is None else _BY_CODE.get(s.zfill(2))
    if row is None:
        return None
    return CnesTypeInfo(row.code, row.description)


def list() -> builtins.list[CnesTypeInfo]:
    """Return the 39 CNES facility types in ascending code order (R2, R4)."""
    return [CnesTypeInfo(row.code, row.description) for row in CNES_TYPE_CNES_TYPE]
