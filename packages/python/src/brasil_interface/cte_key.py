# Copyright 2023-2026 Pietro Bondioli
"""CT-e access key: 44 characters, model 57, 64 or 67, check digit (cteKey.R1 to cteKey.R17)."""

from dataclasses import dataclass
from typing import Final

from brasil_interface._transport_key import (
    build_key,
    format_key,
    is_valid_key,
    key_kind,
    parse_key,
    read_key,
)

__all__ = [
    "CteKeyInfo",
    "CteKeyInput",
    "build",
    "format",
    "get_info",
    "is_valid",
    "parse",
]


@dataclass(frozen=True, slots=True)
class CteKeyInfo:
    """The fields of a valid CT-e access key (cteKey.R6, cteKey.R7)."""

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
class CteKeyInput:
    """The fields `build` takes, all text (cteKey.R11)."""

    uf: str
    year_month: str
    issuer: str
    model: str
    series: str
    number: str
    emission_type: str
    numeric_code: str


_KIND: Final = key_kind("cteKey", {"57": "134578", "64": "1278", "67": "1578"}, 2009)


def is_valid(value: str) -> bool:
    """Return whether `value` is a CT-e access key: the shape, the model (R5) and the digit (R6)."""
    return is_valid_key(_KIND, value)


def format(value: str) -> str:
    """Return the 44 characters in groups of four, separated by spaces (cteKey.R9)."""
    return format_key(_KIND, value)


def parse(value: str) -> str:
    """Return the 44-character canonical form (cteKey.R10)."""
    return parse_key(_KIND, value)


def get_info(value: str) -> CteKeyInfo:
    """Return the fields of a valid CT-e access key (cteKey.R6, cteKey.R7)."""
    return CteKeyInfo(**read_key(_KIND, value))


def build(fields: CteKeyInput) -> str:
    """Return a CT-e access key from its fields and its check digit (cteKey.R11)."""
    return build_key(_KIND, fields)
