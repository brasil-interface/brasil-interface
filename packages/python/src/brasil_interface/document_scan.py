# Copyright 2023-2026 Pietro Bondioli
"""Document scan: find the CPFs and CNPJs in a text, or mask them (documentScan.R1 to R10)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface import cnpj, cpf
from brasil_interface.errors import BrasilInterfaceError, ErrorKind

__all__ = ["DocumentMatch", "find", "mask"]

_MAX_CODE_POINTS: Final = 1_000_000  # documentScan.R1
_SURROGATE: Final = re.compile(r"[\ud800-\udfff]")  # C-NORM-1: a lone surrogate is not text
# R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with no ASCII
# letter or digit beside it.
_CANDIDATE: Final = re.compile(
    r"(?<![0-9A-Za-z])"
    r"(?:([0-9A-Za-z]{2}\.?[0-9A-Za-z]{3}\.?[0-9A-Za-z]{3}/?[0-9A-Za-z]{4}-?[0-9]{2})"
    r"|[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2})"
    r"(?![0-9A-Za-z])",
)
_CNPJ_MASK: Final = "**.***.***/****-**"  # R9: no source gives a CNPJ mask (DEC-403)


@dataclass(frozen=True, slots=True)
class DocumentMatch:
    """A CPF or CNPJ that `find` found in a text (documentScan.R7)."""

    type: str  # `cpf` or `cnpj`
    value: str  # the canonical form: 11 digits, or 14 characters in upper case
    start: int  # position of the first character, in code points, from zero
    end: int  # position right after the last character, in code points


def _text(fn: str, value: object) -> str:
    """Return the value, or raise invalid_input (R1) if it is not text or breaks the cap."""
    if not isinstance(value, str) or len(value) > _MAX_CODE_POINTS or _SURROGATE.search(value):
        msg = f"{fn}: value is not text of 1,000,000 code points or fewer without a lone surrogate"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, msg, rule="documentScan.R1")
    return value


def _scan(fn: str, text: str) -> list[DocumentMatch]:
    """Return the valid matches, left to right, CNPJ before CPF at each position (R5, R6)."""
    _text(fn, text)
    found: list[DocumentMatch] = []
    pos = 0
    while (m := _CANDIDATE.search(text, pos)) is not None:
        is_cnpj = m.group(1) is not None
        area = cnpj if is_cnpj else cpf
        value = area.parse(m.group())
        if area.is_valid(value) and value.strip("0"):
            found.append(DocumentMatch("cnpj" if is_cnpj else "cpf", value, m.start(), m.end()))
            pos = m.end()
        else:
            pos = m.start() + 1
    return found


def find(text: str) -> list[DocumentMatch]:
    """List the valid CPFs and CNPJs in a text, in text order.

    A document written in another form, such as with spaces, is not found. About 1 in 100
    other 11-digit numbers passes as a CPF. Raises invalid_input (documentScan.R1) for a value
    that is not text or is over 1,000,000 code points.
    """
    return _scan("documentScan.find", text)


def mask(text: str) -> str:
    """Return the text with each valid CPF and CNPJ masked (R8, R9).

    A CPF becomes `***.ddd.ddd-**` and a CNPJ becomes `**.***.***/****-**`. The rest of the
    text does not change. Raises invalid_input (documentScan.R1) as `find` does.
    """
    out: list[str] = []
    index = 0
    for doc in _scan("documentScan.mask", text):
        out.append(text[index : doc.start])
        out.append(cpf.format(doc.value, obfuscate=True) if doc.type == "cpf" else _CNPJ_MASK)
        index = doc.end
    out.append(text[index:])
    return "".join(out)
