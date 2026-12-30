# Copyright 2023-2026 Pietro Bondioli
"""NF-e/NFC-e SEFAZ status/rejection codes (cStat): 3 or 4 digits (nfeRejection.R1 to R3)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface._data_nfe_rejection_nfe_rejection import NFE_REJECTION_NFE_REJECTION
from brasil_interface._normalise import Shape, canonical

__all__ = ["NfeRejectionInfo", "get", "is_valid"]


@dataclass(frozen=True, slots=True)
class NfeRejectionInfo:
    """The record of an NF-e cStat code (nfeRejection.R3): code, category, message and fix."""

    code: str
    category: str
    message: str
    fix: str | None


# C-NORM-3: the ASCII space is the only separator. Any other character is invalid (R1).
_SHAPE: Final = Shape(separators=" ", pattern=re.compile(r"[0-9]{3,4}"), rule="nfeRejection.R1")
_BY_CODE: Final = {row.code: row for row in NFE_REJECTION_NFE_REJECTION}


def is_valid(value: str) -> bool:
    """Return whether `value` is one of the 1,113 codes in the bundled table, after R1 (R2).

    `False` can also mean a newer SEFAZ code not yet in the bundled table.
    """
    return get(value) is not None


def get(value: str) -> NfeRejectionInfo | None:
    """Return the record of a code, or None if not in the bundled table (R3, C-NULL-1).

    `None` can also mean a newer SEFAZ code not yet in the bundled table.
    """
    s = canonical(value, _SHAPE)
    row = None if s is None else _BY_CODE.get(s)
    if row is None:
        return None
    return NfeRejectionInfo(row.code, row.category, row.message, row.fix)
