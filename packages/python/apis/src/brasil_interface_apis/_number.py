# Copyright 2023-2026 Pietro Bondioli
"""The JSON of a reply body, with the numbers an int or a float would change kept as their text."""

import json
from dataclasses import dataclass
from typing import Final, cast


@dataclass(frozen=True, slots=True)
class JsonNumber:
    """A JSON number that is not an integer, or `-0`, as its own text (`1e-7` stays `1e-7`)."""

    text: str


MINUS_ZERO: Final = JsonNumber("-0")


def _int_of(text: str) -> int | JsonNumber:
    """Return a JSON integer. `-0` keeps its text, because an int has no sign for zero (DEC-326)."""
    return MINUS_ZERO if text == MINUS_ZERO.text else int(text)


def json_of(text: str) -> object:
    """Return the JSON of a reply body, or None when it is not JSON. No reply shape accepts None."""
    try:
        return cast("object", json.loads(text, parse_float=JsonNumber, parse_int=_int_of))
    except (ValueError, RecursionError):
        return None
