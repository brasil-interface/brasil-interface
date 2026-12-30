# Copyright 2023-2026 Pietro Bondioli
"""MDF-e access key: 44 characters, model 58, and a check digit (mdfeKey.R1 to mdfeKey.R18)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface import cnpj
from brasil_interface._transport_key import (
    build_key,
    format_key,
    is_valid_key,
    key_kind,
    parse_key,
    read_key,
)
from brasil_interface.errors import bad_argument

__all__ = [
    "MdfeKeyInfo",
    "MdfeKeyInput",
    "build",
    "format",
    "get_info",
    "is_valid",
    "parse",
]


@dataclass(frozen=True, slots=True)
class MdfeKeyInfo:
    """The fields of a valid MDF-e access key (mdfeKey.R6, mdfeKey.R7)."""

    uf: str
    year_month: str
    issuer: str
    model: str
    series: str
    number: str
    emission_type: str
    numeric_code: str
    check_digit: str


@dataclass(frozen=True, slots=True)
class MdfeKeyInput:
    """The fields `build` takes, all text (mdfeKey.R11). The model is always 58."""

    uf: str
    year_month: str
    issuer: str
    series: str
    number: str
    emission_type: str
    numeric_code: str


_PERSON_SERIES: Final = re.compile(r"9[2-6][0-9]")  # R18
_KIND: Final = key_kind("mdfeKey", {"58": "123"}, 2012)


def is_valid(value: str) -> bool:
    """Return whether `value` is an MDF-e access key: shape, model (R5) and check digit (R6)."""
    return is_valid_key(_KIND, value)


def format(value: str) -> str:
    """Return the 44 characters in groups of four, separated by spaces (mdfeKey.R9)."""
    return format_key(_KIND, value)


def parse(value: str) -> str:
    """Return the 44-character canonical form (mdfeKey.R10)."""
    return parse_key(_KIND, value)


def get_info(value: str) -> MdfeKeyInfo:
    """Return the fields of a valid MDF-e access key (mdfeKey.R6, mdfeKey.R7)."""
    return MdfeKeyInfo(**read_key(_KIND, value))


def build(fields: MdfeKeyInput) -> str:
    """Return an MDF-e access key from its fields and its check digit (mdfeKey.R11 to R18)."""
    key = build_key(_KIND, fields, "58")
    if not _series_fits(company=cnpj.is_valid(fields.issuer), key=key):
        fn = "mdfeKey.build"
        raise bad_argument(fn, "series", "mdfeKey.R18", "the series does not fit the issuer")
    return key


def _series_fits(*, company: bool, key: str) -> bool:
    """Return whether a company, or a person, may use the series of the key (mdfeKey.R18)."""
    reserved = _PERSON_SERIES.fullmatch(key[22:25]) is not None
    return not reserved if company else reserved or key[34] == "3"
