# Copyright 2023-2026 Pietro Bondioli
"""CNPJ, CPF and NF-e key checks (cnpj.R7, cpf, nfeKey), as `apis` does not depend on `core`."""

import re
from typing import Final

from brasil_interface_apis._text import trim, within_cap

_CNPJ: Final = re.compile(r"[0-9A-Z]{12}[0-9]{2}")
_CPF: Final = re.compile(r"(?!([0-9])\1{10})[0-9]{11}")
_NFE_KEY: Final = re.compile(r"[0-9]{6}[0-9A-Z]{12}[0-9]{26}")
_LOWER: Final = re.compile(r"[a-z]+")  # str.upper would also turn other letters into ASCII ones
_TEN: Final = 10


def _bare(value: object, separators: str) -> str:
    """Return the value without its mask, in capital letters, or "" when it is not text."""
    text = trim(value) if within_cap(value) else ""
    text = text.translate(dict.fromkeys(map(ord, separators)))
    return _LOWER.sub(lambda found: found[0].upper(), text)


def _check_digit(body: str, cycle: int) -> str:
    """Return the mod-11 digit. Weights start at 2 on the right, and again after `cycle`."""
    total = sum((ord(c) - 48) * (i % cycle + 2) for i, c in enumerate(reversed(body)))
    digit = 11 - total % 11
    return str(digit if digit < _TEN else 0)


def _digits_match(text: str, count: int, cycle: int) -> bool:
    """Return whether the last `count` characters are check digits of what comes before each."""
    ends = range(len(text) - count, len(text))
    return all(text[at] == _check_digit(text[:at], cycle) for at in ends)


def cnpj_of(value: object) -> str | None:
    """Return the 14 characters of a valid CNPJ, letters included, else None."""
    text = _bare(value, " ./-")
    return text if _CNPJ.fullmatch(text) and _digits_match(text, 2, 8) else None


def cpf_of(value: object) -> str | None:
    """Return the 11 digits of a valid CPF, else None."""
    text = _bare(value, " .-")
    return text if _CPF.fullmatch(text) and _digits_match(text, 2, 10) else None


def nfe_key_of(value: object) -> str | None:
    """Return the 44 characters of a valid NF-e key, of any model, else None."""
    text = _bare(value, " ")
    return text if _NFE_KEY.fullmatch(text) and _digits_match(text, 1, 8) else None
