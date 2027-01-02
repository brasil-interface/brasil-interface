# Copyright 2023-2026 Pietro Bondioli
"""Phone: Brazilian phone number, fixed or mobile (phone.R1 to phone.R19)."""

import re
import secrets
from typing import Final

from brasil_interface._data import PHONE_AREA_CODES, PHONE_SUBSCRIBERS
from brasil_interface._digits import DIGITS, mask, random_chars
from brasil_interface._isodate import parse_day
from brasil_interface._normalise import Shape, Steps, bounded, canonical, canonical_or_raise, trim
from brasil_interface._options import check_bool
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

__all__ = [
    "format",
    "generate",
    "is_valid",
    "is_valid_landline",
    "is_valid_mobile",
    "is_valid_service",
    "parse",
    "remove_international_dialing_code",
]

# Separators are ( ) - and space (C-NORM-3). `+` is never a separator (phone.R2).
_SHAPE: Final = Shape(
    separators="()- ",
    pattern=re.compile(r"[0-9]{10,11}"),
    rule="phone.R1",
    steps=Steps(
        symbol="phone.R2",
        alphabet="phone.R1",
        length="phone.R1",
        chars=re.compile(r"[0-9]"),
    ),
)
_DDDS: Final = tuple(PHONE_AREA_CODES)
_FIXED_LEN: Final = 10  # DDD and 8 digits
_MOBILE_LEN: Final = 11  # DDD and 9 digits
_MASK_FIXED: Final = "dd dddd-dddd"  # R10
_MASK_MOBILE: Final = "dd ddddd-dddd"  # R10
_SERVICE: Final = re.compile(r"(?:300|303|500|800|900)[0-9]{7}")  # R15


def _invalid(fn: str, message: str, rule: str) -> BrasilInterfaceError:
    """Return the invalid_input error for a value that fails a phone rule."""
    return BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, f"{fn}: {message}", rule=rule)


def _kind_of(s: str, date: str | None = None) -> str | None:
    """Return the kind of subscriber, or None when no prefix fits (R4, R5, R18).

    Only the prefixes that hold on `date` count, or every prefix without one (R17).
    """
    for row in PHONE_SUBSCRIBERS:
        if (row.kind == "landline") != (len(s) == _FIXED_LEN) or not s.startswith(row.prefix, 2):
            continue
        if date is None or (row.valid_from or date) <= date <= (row.valid_until or date):
            return row.kind
    return None


def _checked(fn: str, value: object) -> str:
    """Return the canonical form after the shape (R1, R2) and subscriber (R4, R5, R18) checks."""
    s = canonical_or_raise(fn, value, _SHAPE)
    if _kind_of(s) is None:
        rule = "phone.R4" if len(s) == _MOBILE_LEN else "phone.R5"
        raise _invalid(fn, "subscriber shape is wrong", rule)
    return s


def _valid_kind(fn: str, value: object, as_of: str | None) -> str | None:
    """Return the kind of subscriber of a valid number, else None. Checks `as_of` first (R19)."""
    if as_of is not None and parse_day(as_of) is None:
        raise bad_argument(fn, "asOf", "C-OPT-2", "asOf is not an ISO date")
    s = canonical(value, _SHAPE)
    return _kind_of(s, as_of) if s is not None and s[:2] in PHONE_AREA_CODES else None


def is_valid(value: str, *, as_of: str | None = None) -> bool:
    """Return whether `value` is a phone number: a table DDD and a valid subscriber (R1 to R6).

    `as_of` is an ISO date: only the prefixes that hold on that day count. Without it, a number
    counts if it is valid before or after 1 March 2027 (R17).
    """
    return _valid_kind("phone.isValid", value, as_of) is not None


def is_valid_landline(value: str, *, as_of: str | None = None) -> bool:
    """Return whether `value` is a valid fixed number (R13), on `as_of` when given."""
    return _valid_kind("phone.isValidLandline", value, as_of) == "landline"


def is_valid_mobile(value: str, *, as_of: str | None = None) -> bool:
    """Return whether `value` is a valid mobile number (R14), on `as_of` when given."""
    return _valid_kind("phone.isValidMobile", value, as_of) == "mobile"


def is_valid_service(value: str) -> bool:
    """Return whether `value` is a CNG service number: 10 digits, series 300 to 900 (R15, R16)."""
    s = canonical(value, _SHAPE)
    return s is not None and _SERVICE.fullmatch(s) is not None


def format(value: str) -> str:
    """Return `DD NNNN-NNNN` (fixed) or `DD NNNNN-NNNN` (9 digits). The DDD is not checked (R10)."""
    s = _checked("phone.format", value)
    return mask(_MASK_MOBILE if len(s) == _MOBILE_LEN else _MASK_FIXED, s)


def parse(value: str) -> str:
    """Return the canonical digits of a value that passes the checks of `format` (R11)."""
    return _checked("phone.parse", value)


def remove_international_dialing_code(value: str) -> str:
    """Return the value without a leading `+55` and the blanks after it (R9)."""
    fn = "phone.removeInternationalDialingCode"
    t = bounded(value)
    if not t:
        raise _invalid(fn, "value is empty", "phone.R9")
    if not t.startswith("+55"):
        return t
    rest = trim(t[3:])
    if not rest:
        raise _invalid(fn, "nothing after +55", "phone.R9")
    return rest


def generate(*, formatted: bool = False) -> str:
    """Return a random mobile phone number that passes `is_valid`. Test data only."""
    formatted = check_bool("phone.generate", "formatted", formatted)
    s = f"{secrets.choice(_DDDS)}9{random_chars(_MOBILE_LEN - 3, DIGITS)}"
    return mask(_MASK_MOBILE, s) if formatted else s
