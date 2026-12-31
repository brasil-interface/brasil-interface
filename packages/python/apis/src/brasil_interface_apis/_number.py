# Copyright 2023-2026 Pietro Bondioli
"""The JSON of a reply body, with the numbers an int or a float would change kept as their text."""

import json
import re
from dataclasses import dataclass
from itertools import accumulate
from typing import Final, cast


@dataclass(frozen=True, slots=True)
class JsonNumber:
    """A JSON number that is not an integer, or `-0`, as its own text (`1e-7` stays `1e-7`)."""

    text: str


MINUS_ZERO: Final = JsonNumber("-0")


MAX_DEPTH: Final = 100
# int() refuses a longer text when a program sets the lowest limit Python allows. No reader takes
# such a count.
MAX_INT_TEXT: Final = 640
STRING: Final = re.compile(r'"[^"\\]*+(?:\\.[^"\\]*+)*+"?', re.DOTALL)
# It looks only where a number starts, so that its time grows with the body alone.
LONG_NUMBER: Final = re.compile(r"(?<![-+.0-9eE])[-+.0-9eE]{10001}")
SURROGATE: Final = re.compile(r"\\u[dD][89a-fA-F]")
# An escape: a surrogate pair, a surrogate alone (group 1), or any other.
ESCAPE: Final = re.compile(
    r"\\(?:u[dD][89abAB][0-9a-fA-F]{2}\\u[dD][c-fC-F][0-9a-fA-F]{2}|(u[dD][89a-fA-F])|.)",
    re.DOTALL,
)
NOT_BRACKETS: Final = bytes(set(range(256)) - set(b"[]{}"))
STEP: Final = {ord("["): 1, ord("{"): 1, ord("]"): -1, ord("}"): -1}


def _readable(text: str) -> bool:
    """Return whether a body may be parsed: its nesting, numbers and escapes (DEC-800, DEC-801)."""
    if SURROGATE.search(text) and any(m[1] for m in ESCAPE.finditer(text)):
        return False
    bare = STRING.sub(" ", text)
    if LONG_NUMBER.search(bare):
        return False
    brackets = bare.encode("utf-8").translate(None, NOT_BRACKETS)
    return max(accumulate(map(STEP.__getitem__, brackets)), default=0) <= MAX_DEPTH


def _int_of(text: str) -> int | JsonNumber:
    """Return a JSON integer. `-0` keeps its text (DEC-326), as does one too long for int()."""
    if text == MINUS_ZERO.text:
        return MINUS_ZERO
    return JsonNumber(text) if len(text) > MAX_INT_TEXT else int(text)


def json_of(text: str) -> object:
    """Return the JSON of a reply body, or None when it is not JSON or not readable.

    No reply shape accepts None.
    """
    if not _readable(text):
        return None
    try:
        return cast("object", json.loads(text, parse_float=JsonNumber, parse_int=_int_of))
    except ValueError:
        return None
