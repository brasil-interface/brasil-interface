# Copyright 2023-2026 Pietro Bondioli
"""CT-e and MDF-e access keys: the layout they share, and what differs (R1 to R17 of each area)."""

import re
from collections.abc import Callable, Mapping
from dataclasses import asdict, dataclass, is_dataclass
from typing import Final

from brasil_interface import cnpj, cpf
from brasil_interface._digits import key_check_digit, mask
from brasil_interface._json import camel
from brasil_interface._normalise import Shape, Steps, canonical, canonical_or_raise
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

_MASK: Final = "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd"
_LAYOUT: Final = re.compile(r"[0-9]{6}[A-Z0-9]{12}[0-9]{26}")  # R4
_ALNUM: Final = re.compile(r"[A-Z0-9]")
_UF: Final = re.compile(r"1[1-7]|2[1-9]|3[1235]|4[123]|5[0123]")  # R12
_YEAR_MONTH: Final = re.compile(r"20[0-9]{2}-(?:0[1-9]|1[0-2])")  # R13
_PADDED_CPF: Final = re.compile(r"000[0-9]{11}")  # R14
_SERIES: Final = re.compile(r"[0-9]{1,3}")  # R15
_NUMBER: Final = re.compile(r"(?!0+$)[0-9]{1,9}")  # R15: not zero
_NUMERIC_CODE: Final = re.compile(r"[0-9]{8}")  # R17


@dataclass(frozen=True, slots=True)
class KeyKind:
    """What differs between the CT-e key and the MDF-e key. Both number their rules the same way."""

    domain: str  # `cteKey` or `mdfeKey`: the prefix of the function and rule ids
    models: Mapping[str, str]  # each model, with the emission types it allows (R5, R16)
    first_year: int  # the first year of the document (R13)
    shape: Shape


def key_kind(domain: str, models: Mapping[str, str], first_year: int) -> KeyKind:
    """Return the kind of one area. Positions 7-18 may be upper-case letters (R4)."""
    shape = Shape(
        separators=" ",
        pattern=_LAYOUT,
        rule=f"{domain}.R4",
        upper=True,
        steps=Steps(
            symbol=f"{domain}.R2",
            alphabet=f"{domain}.R1",
            length=f"{domain}.R1",
            chars=_ALNUM,
            size=44,
        ),
    )
    return KeyKind(domain=domain, models=models, first_year=first_year, shape=shape)


def _checked(fn: str, value: object, kind: KeyKind) -> str:
    """Return the canonical form, or raise for its shape (R1 to R4) or its model (R5)."""
    s = canonical_or_raise(fn, value, kind.shape)
    if s[20:22] not in kind.models:
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            fn,
            f"{fn}: the model is not one of this area",
            rule=f"{kind.domain}.R5",
        )
    return s


def _check_ok(s: str) -> bool:
    """Return whether position 44 is the check digit of the first 43 (R6)."""
    return s[43] == key_check_digit(s[:43])


def is_valid_key(kind: KeyKind, value: str) -> bool:
    """Return whether `value` is a key of this area: shape, model (R5) and check digit (R6)."""
    s = canonical(value, kind.shape)
    return s is not None and s[20:22] in kind.models and _check_ok(s)


def format_key(kind: KeyKind, value: str) -> str:
    """Return the 44 characters in groups of four (R9)."""
    return mask(_MASK, _checked(f"{kind.domain}.format", value, kind))


def parse_key(kind: KeyKind, value: str) -> str:
    """Return the 44-character canonical form (R10)."""
    return _checked(f"{kind.domain}.parse", value, kind)


def read_key(kind: KeyKind, value: str) -> dict[str, str]:
    """Return the fields of a valid key by position (R6, R7). The year reads as 20AA (R8)."""
    fn = f"{kind.domain}.getInfo"
    s = _checked(fn, value, kind)
    if not _check_ok(s):
        raise BrasilInterfaceError(
            ErrorKind.INVALID_CHECK_DIGIT,
            fn,
            f"{fn}: check digit does not match",
            rule=f"{kind.domain}.R6",
        )
    return {
        "uf": s[0:2],
        "year_month": f"20{s[2:4]}-{s[4:6]}",
        "issuer": s[6:20],
        "model": s[20:22],
        "series": s[22:25],
        "number": s[25:34],
        "emission_type": s[34],
        "numeric_code": s[35:43],
        "check_digit": s[43],
    }


type _Reader = Callable[[str, KeyKind, str], str | None]


def _year_month(s: str, kind: KeyKind, _model: str) -> str | None:
    """Return the AAMM of a `YYYY-MM` from the first year on (R13)."""
    if _YEAR_MONTH.fullmatch(s) is None or int(s[:4]) < kind.first_year:
        return None
    return s[2:4] + s[5:]


def _issuer_of(value: str, _kind: KeyKind, _model: str) -> str | None:
    """Return the 14 characters of a CNPJ, or of a CPF after three zeros (R14). None if neither."""
    if cnpj.is_valid(value):
        company = cnpj.parse(value)
        return None if company == "0" * 14 else company
    person = value[3:] if _PADDED_CPF.fullmatch(value) else value
    return f"000{cpf.parse(person)}" if cpf.is_valid(person) else None


# The fields of `build`, in the order of the key, which is the order they are checked in (R11).
# Each reader gives the characters the field takes in the key, or None when it breaks its rule.
_READERS: Final[tuple[tuple[str, str, _Reader], ...]] = (
    ("uf", "R12", lambda s, _k, _m: s if _UF.fullmatch(s) else None),
    ("year_month", "R13", _year_month),
    ("issuer", "R14", _issuer_of),
    ("model", "R5", lambda s, k, _m: s if s in k.models else None),
    ("series", "R15", lambda s, _k, _m: s.zfill(3) if _SERIES.fullmatch(s) else None),
    ("number", "R15", lambda s, _k, _m: s.zfill(9) if _NUMBER.fullmatch(s) else None),
    (
        "emission_type",
        "R16",
        lambda s, k, m: s if len(s) == 1 and s in k.models[m] else None,
    ),
    ("numeric_code", "R17", lambda s, _k, _m: s if _NUMERIC_CODE.fullmatch(s) else None),
)


def build_key(kind: KeyKind, fields: object, model: str | None = None) -> str:
    """Return a key from its fields and check digit (R11). `model` fixes the model of an area."""
    fn = f"{kind.domain}.build"
    if not is_dataclass(fields) or isinstance(fields, type):
        raise bad_argument(fn, "fields", f"{kind.domain}.R11", "fields must be a record")
    values: dict[str, object] = asdict(fields)
    if model is not None:
        values["model"] = model
    body = ""
    for name, rule, read in _READERS:
        value = values.get(name)
        text = read(value, kind, body[20:22]) if isinstance(value, str) else None
        if text is None:
            broken = f"{kind.domain}.{rule}" if isinstance(value, str) else f"{kind.domain}.R11"
            raise bad_argument(fn, camel(name), broken, f"bad {camel(name)}")
        body += text
    return body + key_check_digit(body)
