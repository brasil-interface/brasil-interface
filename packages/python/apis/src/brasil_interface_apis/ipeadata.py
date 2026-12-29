# Copyright 2023-2026 Pietro Bondioli
"""IPEADATA OData v4 client: series metadata and observations (ipeadata.R1 to R8)."""

import re
import urllib.parse
from dataclasses import dataclass
from typing import Final

from brasil_interface_apis._decimal import decimal_of
from brasil_interface_apis._isodate import parse_day
from brasil_interface_apis._text import trim, within_cap
from brasil_interface_apis.errors import (
    ApiErrorKind,
    BrasilInterfaceApiError,
    bad_argument,
    bad_input,
)
from brasil_interface_apis.http import (
    NOT_FOUND_STATUS,
    JsonNumber,
    client_of,
    field_of,
    get,
    items_of,
    json_of,
    mismatch,
    object_of,
    text_field,
    text_or_null,
)

__all__ = [
    "SeriesMetadata",
    "SeriesValue",
    "get_metadata",
    "get_values",
]

_BASE_URL: Final = "https://www.ipeadata.gov.br"
_API_PREFIX: Final = "/api/odata4"
_INT32_MIN: Final = -(2**31)
_INT32_MAX: Final = 2**31 - 1
_MAX_EXP: Final = 324
_INT_RE: Final = re.compile(r"-?[0-9]+")
_DECIMAL_TOKEN: Final = re.compile(r"^(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$")
_DATE_PREFIX: Final = re.compile(r"^([0-9]{4}-[0-9]{2}-[0-9]{2})(?:\Z|T)")


@dataclass(frozen=True, slots=True)
class SeriesMetadata:
    """Metadata record of one IPEADATA series (ipeadata.R3)."""

    code: str
    name: str | None
    comment: str | None
    updated_at: str | None
    base: str | None
    source_acronym: str | None
    source_name: str | None
    source_url: str | None
    frequency: str | None
    unit: str | None
    multiplier: str | None
    status: str | None
    theme_code: int
    country_code: str | None
    numeric: bool | None


@dataclass(frozen=True, slots=True)
class SeriesValue:
    """One observation of an IPEADATA time series (ipeadata.R4)."""

    code: str
    date: str
    value: str | None
    territory_level: str
    territory_code: str


def _series_code_of(fn: str, value: object) -> str:
    """Return trimmed series code, keeping case (ipeadata.R1)."""
    if not isinstance(value, str):
        raise bad_input(fn, "seriesCode", "ipeadata.R1", "seriesCode must be a string")
    if not within_cap(value):
        raise bad_argument(
            fn,
            "seriesCode",
            "ipeadata.R1",
            "seriesCode is longer than 256 code points",
        )
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        raise bad_input(
            fn,
            "seriesCode",
            "ipeadata.R1",
            "seriesCode is not valid text",
        ) from None
    text = trim(value)
    if not text:
        raise bad_argument(fn, "seriesCode", "ipeadata.R1", "seriesCode is empty")
    return text


def _encode_literal(text: str) -> str:
    """Double single quotes and RFC 3986 percent-encode UTF-8 bytes (ipeadata.R2)."""
    return urllib.parse.quote(text.replace("'", "''"), safe="-._~")


def _opt_bool(fn: str, raw: dict[str, object], name: str) -> bool | None:
    value = field_of(fn, raw, name)
    if value is None:
        return None
    if type(value) is not bool:
        raise mismatch(fn)
    return value


def _req_int32(fn: str, raw: dict[str, object], name: str) -> int:
    text = decimal_of(fn, raw, name)
    if _INT_RE.fullmatch(text) is None:
        raise mismatch(fn)
    n = int(text)
    if n < _INT32_MIN or n > _INT32_MAX:
        raise mismatch(fn)
    return n


def _plain_decimal(fn: str, raw: dict[str, object], name: str) -> str | None:
    """Expand a JSON number (including e/E with |exp| <= 324) to plain decimal text (DEC-530)."""
    value = field_of(fn, raw, name)
    if value is None:
        return None
    if type(value) is int:
        token = str(value)
    elif isinstance(value, JsonNumber):
        token = value.text
    else:
        raise mismatch(fn)
    match = _DECIMAL_TOKEN.fullmatch(token)
    if match is None:
        raise mismatch(fn)
    sign, int_part, frac_part, exp_str = match.groups()
    frac = frac_part or ""
    exp = int(exp_str) if exp_str is not None else 0
    if abs(exp) > _MAX_EXP:
        raise mismatch(fn)
    digits = int_part + frac
    point = len(int_part) + exp
    if point <= 0:
        out = "0." + ("0" * (-point)) + digits
    elif point >= len(digits):
        out = digits + ("0" * (point - len(digits)))
    else:
        out = digits[:point] + "." + digits[point:]
    if "." in out:
        head, tail = out.split(".", 1)
        head = head.lstrip("0") or "0"
        tail = tail.rstrip("0")
        out = f"{head}.{tail}" if tail else head
    else:
        out = out.lstrip("0") or "0"
    return "0" if out == "0" else f"{sign}{out}"


def _iso_date_prefix(fn: str, raw: dict[str, object], name: str) -> str:
    value = text_field(fn, raw, name)
    match = _DATE_PREFIX.match(value)
    if match is None:
        raise mismatch(fn)
    day = match.group(1)
    if parse_day(day) is None:
        raise mismatch(fn)
    return day


def _metadata_of(fn: str, item: object) -> SeriesMetadata:
    raw = object_of(fn, item)
    return SeriesMetadata(
        code=text_field(fn, raw, "SERCODIGO"),
        name=text_or_null(fn, raw, "SERNOME"),
        comment=text_or_null(fn, raw, "SERCOMENTARIO"),
        updated_at=text_or_null(fn, raw, "SERATUALIZACAO"),
        base=text_or_null(fn, raw, "BASNOME"),
        source_acronym=text_or_null(fn, raw, "FNTSIGLA"),
        source_name=text_or_null(fn, raw, "FNTNOME"),
        source_url=text_or_null(fn, raw, "FNTURL"),
        frequency=text_or_null(fn, raw, "PERNOME"),
        unit=text_or_null(fn, raw, "UNINOME"),
        multiplier=text_or_null(fn, raw, "MULNOME"),
        status=text_or_null(fn, raw, "SERSTATUS"),
        theme_code=_req_int32(fn, raw, "TEMCODIGO"),
        country_code=text_or_null(fn, raw, "PAICODIGO"),
        numeric=_opt_bool(fn, raw, "SERNUMERICA"),
    )


def _value_of(fn: str, item: object) -> SeriesValue:
    raw = object_of(fn, item)
    return SeriesValue(
        code=text_field(fn, raw, "SERCODIGO"),
        date=_iso_date_prefix(fn, raw, "VALDATA"),
        value=_plain_decimal(fn, raw, "VALVALOR"),
        territory_level=text_field(fn, raw, "NIVNOME"),
        territory_code=text_field(fn, raw, "TERCODIGO"),
    )


def get_metadata(
    series_code: str,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> SeriesMetadata | None:
    """Return metadata of one IPEADATA series, or None when not found."""
    fn = "ipeadata.getMetadata"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    code = _encode_literal(_series_code_of(fn, series_code))
    reply = get(client, f"{_API_PREFIX}/Metadados('{code}')")
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(
            ApiErrorKind.NOT_FOUND,
            fn,
            f"{fn}: HTTP 404",
            rule="ipeadata.R6",
        )
    rows = items_of(fn, field_of(fn, object_of(fn, json_of(reply.text)), "value"))
    if not rows:
        return None
    if len(rows) != 1:
        raise mismatch(fn)
    return _metadata_of(fn, rows[0])


def get_values(
    series_code: str,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[SeriesValue]:
    """Return every observation of one IPEADATA series in service order."""
    fn = "ipeadata.getValues"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    code = _encode_literal(_series_code_of(fn, series_code))
    reply = get(client, f"{_API_PREFIX}/ValoresSerie(SERCODIGO='{code}')")
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(
            ApiErrorKind.NOT_FOUND,
            fn,
            f"{fn}: HTTP 404",
            rule="ipeadata.R6",
        )
    rows = items_of(fn, field_of(fn, object_of(fn, json_of(reply.text)), "value"))
    return [_value_of(fn, row) for row in rows]
