# Copyright 2023-2026 Pietro Bondioli
"""National NFS-e DPS 45-character identifier (TSIdDPS, nfseDps.R1 to R3)."""

import re
import string
from dataclasses import dataclass
from typing import Final, NoReturn

from brasil_interface._normalise import Shape, canonical, canonical_or_raise, trim
from brasil_interface.errors import BrasilInterfaceError, ErrorKind

__all__ = [
    "NfseDpsIdInfo",
    "NfseDpsIdInput",
    "build_id",
    "is_valid_id",
    "parse_id",
]

_ASCII_UPPER: Final = str.maketrans(string.ascii_lowercase, string.ascii_uppercase)
_MUN_RE: Final = re.compile(r"[0-9]{7}", re.ASCII)
_CPF_RE: Final = re.compile(r"[0-9]{11}", re.ASCII)
_CNPJ_RE: Final = re.compile(r"[0-9A-Z]{14}", re.ASCII)
_SERIES_RE: Final = re.compile(r"[0-9]{1,5}", re.ASCII)
_NUMBER_RE: Final = re.compile(r"[0-9]{1,15}", re.ASCII)


@dataclass(frozen=True, slots=True)
class NfseDpsIdInput:
    """Input fields for `build_id` (nfseDps.R3)."""

    municipality_code: str
    insc_type: str
    insc: str
    series: str
    number: str


@dataclass(frozen=True, slots=True)
class NfseDpsIdInfo:
    """Parsed fields of a valid NFS-e Nacional DPS identifier (nfseDps.R2)."""

    municipality_code: str
    insc_type: str
    insc: str
    series: str
    number: str


_SHAPE: Final = Shape(
    separators=" ",
    pattern=re.compile(r"DPS[0-9]{7}(?:1000[0-9]{11}|2[0-9A-Z]{14})[0-9]{20}", re.ASCII),
    rule="nfseDps.R1",
    upper=True,
)


def is_valid_id(value: str) -> bool:
    """Return whether `value` is a valid 45-char NFS-e DPS identifier (nfseDps.R1)."""
    return canonical(value, _SHAPE) is not None


def parse_id(value: str) -> NfseDpsIdInfo:
    """Parse a valid 45-char DPS identifier into its fields (nfseDps.R1, nfseDps.R2)."""
    s = canonical_or_raise("nfseDps.parseId", value, _SHAPE)
    insc_type = s[10]
    insc = s[14:25] if insc_type == "1" else s[11:25]
    return NfseDpsIdInfo(
        municipality_code=s[3:10],
        insc_type=insc_type,
        insc=insc,
        series=s[25:30],
        number=s[30:45],
    )


def _fail_build(msg: str) -> NoReturn:
    raise BrasilInterfaceError(
        ErrorKind.INVALID_INPUT,
        "nfseDps.buildId",
        f"nfseDps.buildId: {msg}",
        rule="nfseDps.R3",
    )


def _trim_field(value: object) -> str:
    if not isinstance(value, str):
        _fail_build("all DPS identifier fields must be strings")
    return trim(value)


def _require_input(raw: object) -> NfseDpsIdInput:
    if not isinstance(raw, NfseDpsIdInput):
        _fail_build("fields must be an NfseDpsIdInput")
    return raw


def build_id(fields: NfseDpsIdInput) -> str:
    """Build a 45-char NFS-e Nacional DPS identifier from its fields (nfseDps.R1, nfseDps.R3)."""
    fields = _require_input(fields)
    mun = _trim_field(fields.municipality_code)
    tp = _trim_field(fields.insc_type)
    doc = _trim_field(fields.insc).translate(_ASCII_UPPER)
    ser = _trim_field(fields.series)
    num = _trim_field(fields.number)

    if _MUN_RE.fullmatch(mun) is None:
        _fail_build("invalid municipalityCode")

    if tp == "1":
        if _CPF_RE.fullmatch(doc) is None:
            _fail_build("invalid CPF insc")
        padded_insc = f"000{doc}"
    elif tp == "2":
        if _CNPJ_RE.fullmatch(doc) is None:
            _fail_build("invalid CNPJ insc")
        padded_insc = doc
    else:
        _fail_build("invalid inscType")

    if _SERIES_RE.fullmatch(ser) is None or _NUMBER_RE.fullmatch(num) is None:
        _fail_build("invalid series or number")

    return f"DPS{mun}{tp}{padded_insc}{ser.zfill(5)}{num.zfill(15)}"
