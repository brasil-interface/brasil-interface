# Copyright 2023-2026 Pietro Bondioli
"""IBGE SIDRA aggregate tables client (ibgeSidra.R1 to R8)."""

import re
import sys
from dataclasses import dataclass
from typing import Final, cast

from brasil_interface_apis._text import trim, within_cap
from brasil_interface_apis.errors import bad_argument
from brasil_interface_apis.http import Refusal, client_of, get_json, mismatch, object_of

__all__ = [
    "SidraCategory",
    "SidraClassificationFilter",
    "SidraQuery",
    "SidraValue",
    "query",
]

_FN: Final = "ibgeSidra.query"
_BASE_URL: Final = "https://apisidra.ibge.gov.br"
_MAX_CLASSIFICATIONS: Final = 10
_FIRST_CLASSIFICATION_DIM: Final = 4
_HEADER_NC: Final = "Nível Territorial (Código)"
_HEADER_V: Final = "Valor"
_DIGITS: Final = re.compile(r"^[0-9]+$")
_TERRITORY: Final = re.compile(r"^(?:all|[0-9]+(?:[,-][0-9]+)*)$")
_VARIABLE: Final = re.compile(r"^(?:all|allxp|[0-9]+(?:,[0-9]+)*)$")
_PERIOD: Final = re.compile(
    r"^(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)$",
)
_DECIMAL: Final = re.compile(r"^-?[0-9]+(?:\.[0-9]+)?$")
_RANGE_CODE: Final = re.compile(r"^[A-WY-Z]$")
_DIM_NAME: Final = re.compile(r"^D0*([1-9][0-9]*|0)N$")
_MAX_DIM_DIGITS: Final = 18
_SPECIAL_MARKS: Final[dict[str, str]] = {
    "-": "zero",
    "..": "not_applicable",
    "...": "not_available",
    "X": "suppressed",
}


@dataclass(frozen=True, slots=True)
class SidraClassificationFilter:
    """One classification filter passed in `SidraQuery.classifications` (ibgeSidra.R1, R2)."""

    id: str
    categories: str


@dataclass(frozen=True, slots=True)
class SidraQuery:
    """Query parameters for an IBGE SIDRA aggregate table (ibgeSidra.R1, R2)."""

    table: str
    territory_level: str
    territory: str
    variable: str
    period: str
    classifications: list[SidraClassificationFilter] | None = None


@dataclass(frozen=True, slots=True)
class SidraCategory:
    """One classification dimension returned on a SIDRA data row (ibgeSidra.R4)."""

    classification: str
    code: str
    name: str


@dataclass(frozen=True, slots=True)
class SidraValue:
    """One data row returned by IBGE SIDRA (ibgeSidra.R4, R5)."""

    level_code: str
    level_name: str
    territory_code: str
    territory_name: str
    variable_code: str
    variable_name: str
    period_code: str
    period_name: str
    unit_code: str | None
    unit_name: str | None
    classifications: list[SidraCategory]
    value: str | None
    status: str | None
    range_code: str | None


def _check_text(field: str, value: object, pattern: re.Pattern[str]) -> str:
    if not isinstance(value, str):
        raise bad_argument(_FN, field, "ibgeSidra.R1", f"{field} must be valid text")
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        raise bad_argument(_FN, field, "ibgeSidra.R1", f"{field} must be valid text") from None
    if not within_cap(value):
        raise bad_argument(_FN, field, "ibgeSidra.R1", f"{field} is longer than 256 code points")
    text = trim(value)
    if not text:
        raise bad_argument(_FN, field, "ibgeSidra.R1", f"{field} is empty")
    if not pattern.fullmatch(text):
        raise bad_argument(_FN, field, "ibgeSidra.R2", f"{field} has an invalid SIDRA value")
    return text


def _check_classifications(raw: object) -> list[tuple[str, str]]:
    if raw is None:
        return []
    if not isinstance(raw, list):
        raise bad_argument(_FN, "classifications", "ibgeSidra.R1", "classifications must be a list")
    items = cast("list[object]", raw)
    if len(items) > _MAX_CLASSIFICATIONS:
        raise bad_argument(
            _FN,
            "classifications",
            "ibgeSidra.R2",
            f"classifications accepts at most {_MAX_CLASSIFICATIONS} entries",
        )
    out: list[tuple[str, str]] = []
    for item in items:
        if not isinstance(item, SidraClassificationFilter):
            raise bad_argument(
                _FN,
                "classifications",
                "ibgeSidra.R1",
                "entry must be a SidraClassificationFilter",
            )
        out.append(
            (
                _check_text("id", item.id, _DIGITS),
                _check_text("categories", item.categories, _TERRITORY),
            ),
        )
    return out


def _req_str(row: dict[str, object], key: str) -> str:
    value = row.get(key)
    if not isinstance(value, str):
        raise mismatch(_FN)
    return value


def _opt_str(row: dict[str, object], key: str) -> str | None:
    value = row.get(key)
    if value is None:
        return None
    if not isinstance(value, str):
        raise mismatch(_FN)
    return value if value != "" else None


def _value_of(row: dict[str, object]) -> tuple[str | None, str | None, str | None]:
    raw = _req_str(row, "V")
    mark = _SPECIAL_MARKS.get(raw)
    if mark is not None:
        return None, mark, None
    if _RANGE_CODE.fullmatch(raw):
        return None, "range", raw
    if _DECIMAL.fullmatch(raw):
        return raw, None, None
    raise mismatch(_FN)


def _classification_slots(header: dict[str, object]) -> list[tuple[int, str]]:
    slots: list[tuple[int, str]] = []
    for key, value in header.items():
        match = _DIM_NAME.fullmatch(key)
        if not match:
            continue
        # An index over the range is the largest one, which no row has.
        digits = match.group(1)
        index = int(digits) if len(digits) <= _MAX_DIM_DIGITS else sys.maxsize
        if index < _FIRST_CLASSIFICATION_DIM:
            continue
        if not isinstance(value, str):
            raise mismatch(_FN)
        slots.append((index, value))
    slots.sort(key=lambda pair: pair[0])
    return slots


def _row_of(item: object, slots: list[tuple[int, str]]) -> SidraValue:
    row = object_of(_FN, item)
    value, status, range_code = _value_of(row)
    classifications = [
        SidraCategory(
            classification=label,
            code=_req_str(row, f"D{idx}C"),
            name=_req_str(row, f"D{idx}N"),
        )
        for idx, label in slots
    ]
    return SidraValue(
        level_code=_req_str(row, "NC"),
        level_name=_req_str(row, "NN"),
        territory_code=_req_str(row, "D1C"),
        territory_name=_req_str(row, "D1N"),
        variable_code=_req_str(row, "D2C"),
        variable_name=_req_str(row, "D2N"),
        period_code=_req_str(row, "D3C"),
        period_name=_req_str(row, "D3N"),
        unit_code=_opt_str(row, "MC"),
        unit_name=_opt_str(row, "MN"),
        classifications=classifications,
        value=value,
        status=status,
        range_code=range_code,
    )


def _parse_body(body: object) -> list[SidraValue]:
    if not isinstance(body, list) or not body:
        raise mismatch(_FN)
    rows = cast("list[object]", body)
    raw_header = rows[0]
    if not isinstance(raw_header, dict):
        raise mismatch(_FN)
    header = cast("dict[str, object]", raw_header)
    if header.get("NC") != _HEADER_NC or header.get("V") != _HEADER_V:
        raise mismatch(_FN)
    slots = _classification_slots(header)
    return [_row_of(item, slots) for item in rows[1:]]


def query(
    query: SidraQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[SidraValue]:
    """Query an IBGE SIDRA aggregate table. Live limit is 100,000 values per request."""
    client = client_of(_FN, _BASE_URL, base_url, timeout, user_agent)
    if not isinstance(cast("object", query), SidraQuery):
        raise bad_argument(_FN, "query", "ibgeSidra.R1", "query must be a SidraQuery")
    table = _check_text("table", query.table, _DIGITS)
    level = _check_text("territoryLevel", query.territory_level, _DIGITS)
    territory = _check_text("territory", query.territory, _TERRITORY)
    variable = _check_text("variable", query.variable, _VARIABLE)
    period = _check_text("period", query.period, _PERIOD)
    classifications = _check_classifications(query.classifications)
    encoded_period = period.replace(" ", "%20")
    path = f"/values/t/{table}/n{level}/{territory}/v/{variable}/p/{encoded_period}"
    for cid, cats in classifications:
        path = f"{path}/c{cid}/{cats}"
    body = get_json(client, path, Refusal(field="query", rule="ibgeSidra.R6"))
    return _parse_body(body)
