"""Reference client for ibgeSidra.query (domains/ibgeSidra/rules.pt-br.md), run against recorded fixtures."""

import re
import sys
from typing import Any, cast

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, trim

DEFAULT_BASE = "https://apisidra.ibge.gov.br"
BAD_REQUEST = 400
MAX_CLASSIFICATIONS = 10
FIRST_DIM_INDEX = 4
MAX_DIM_DIGITS = 18  # int() raises past 4300 digits
HEADER_NC = "Nível Territorial (Código)"
HEADER_V = "Valor"
ALLOWED_KEYS = frozenset(["table", "territoryLevel", "territory", "variable", "period", "classifications"])
FILTER_KEYS = frozenset(["id", "categories"])
DIGITS_RE = re.compile(r"^[0-9]+$")
TERRITORY_RE = re.compile(r"^(?:all|[0-9]+(?:[,-][0-9]+)*)$")
VARIABLE_RE = re.compile(r"^(?:all|allxp|[0-9]+(?:,[0-9]+)*)$")
PERIOD_RE = re.compile(r"^(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)$")
DECIMAL_RE = re.compile(r"^-?[0-9]+(?:\.[0-9]+)?$")
RANGE_RE = re.compile(r"^[A-WY-Z]$")
DIM_NAME_RE = re.compile(r"^D0*([1-9][0-9]*|0)N$")
SPECIAL_MARKS = {
    "-": "zero",
    "..": "not_applicable",
    "...": "not_available",
    "X": "suppressed",
}


def _check_text(raw: object, pattern: re.Pattern[str]) -> str:
    if not isinstance(raw, str):
        raise RefError(kind="invalid_argument")
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_argument") from None
    text = trim(raw)
    if not text or not pattern.fullmatch(text):
        raise RefError(kind="invalid_argument")
    return text


def _check_classifications(query: dict[str, Any]) -> list[tuple[str, str]]:
    raw = query.get("classifications")
    if raw is None:
        return []
    if not isinstance(raw, list):
        raise RefError(kind="invalid_argument")
    items = cast("list[object]", raw)
    if len(items) > MAX_CLASSIFICATIONS:
        raise RefError(kind="invalid_argument")
    out: list[tuple[str, str]] = []
    for item in items:
        if not isinstance(item, dict):
            raise RefError(kind="invalid_argument")
        entry = cast("dict[str, Any]", item)
        for key in entry:
            if key not in FILTER_KEYS:
                raise RefError(kind="invalid_argument")
        cid = _check_text(entry.get("id"), DIGITS_RE)
        cats = _check_text(entry.get("categories"), TERRITORY_RE)
        out.append((cid, cats))
    return out


def _req_str(row: dict[str, Any], key: str) -> str:
    v = row.get(key)
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def _opt_str(row: dict[str, Any], key: str) -> str | None:
    if key not in row or row[key] is None:
        return None
    v = row[key]
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v if v != "" else None


def _value_of(row: dict[str, Any]) -> tuple[str | None, str | None, str | None]:
    raw = _req_str(row, "V")
    mark = SPECIAL_MARKS.get(raw)
    if mark is not None:
        return None, mark, None
    if RANGE_RE.fullmatch(raw):
        return None, "range", raw
    if DECIMAL_RE.fullmatch(raw):
        return raw, None, None
    raise RefError(kind="upstream")


def _classification_slots(header: dict[str, Any]) -> list[tuple[int, str]]:
    slots: list[tuple[int, str]] = []
    for key, value in header.items():
        match = DIM_NAME_RE.fullmatch(key)
        if not match:
            continue
        # An index over the range is the largest one, which no row has.
        digits = match.group(1)
        index = int(digits) if len(digits) <= MAX_DIM_DIGITS else sys.maxsize
        if index < FIRST_DIM_INDEX:
            continue
        if not isinstance(value, str):
            raise RefError(kind="upstream")
        slots.append((index, value))
    slots.sort(key=lambda pair: pair[0])
    return slots


def _row_of(item: object, slots: list[tuple[int, str]]) -> dict[str, Any]:
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    value, status, range_code = _value_of(row)
    classifications = [
        {
            "classification": label,
            "code": _req_str(row, f"D{idx}C"),
            "name": _req_str(row, f"D{idx}N"),
        }
        for idx, label in slots
    ]
    return {
        "levelCode": _req_str(row, "NC"),
        "levelName": _req_str(row, "NN"),
        "territoryCode": _req_str(row, "D1C"),
        "territoryName": _req_str(row, "D1N"),
        "variableCode": _req_str(row, "D2C"),
        "variableName": _req_str(row, "D2N"),
        "periodCode": _req_str(row, "D3C"),
        "periodName": _req_str(row, "D3N"),
        "unitCode": _opt_str(row, "MC"),
        "unitName": _opt_str(row, "MN"),
        "classifications": classifications,
        "value": value,
        "status": status,
        "rangeCode": range_code,
    }


def _parse_body(body: object) -> list[dict[str, Any]]:
    if not isinstance(body, list) or not body:
        raise RefError(kind="upstream")
    rows = cast("list[object]", body)
    header = rows[0]
    if not isinstance(header, dict):
        raise RefError(kind="upstream")
    h = cast("dict[str, Any]", header)
    if h.get("NC") != HEADER_NC or h.get("V") != HEADER_V:
        raise RefError(kind="upstream")
    slots = _classification_slots(h)
    return [_row_of(item, slots) for item in rows[1:]]


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object]:
    """Answer one ibgeSidra.query case (options, query shape/keys, fields in order: R8)."""
    del contract
    opts: dict[str, Any] = case.get("options") or {}
    base = base_url(opts, DEFAULT_BASE)
    raw_query = case["args"][0]
    if not isinstance(raw_query, dict):
        raise RefError(kind="invalid_argument")
    q = cast("dict[str, Any]", raw_query)
    for key in q:
        if key not in ALLOWED_KEYS:
            raise RefError(kind="invalid_argument")
    table = _check_text(q.get("table"), DIGITS_RE)
    level = _check_text(q.get("territoryLevel"), DIGITS_RE)
    territory = _check_text(q.get("territory"), TERRITORY_RE)
    variable = _check_text(q.get("variable"), VARIABLE_RE)
    period = _check_text(q.get("period"), PERIOD_RE)
    classifications = _check_classifications(q)
    encoded_period = period.replace(" ", "%20")
    path = f"/values/t/{table}/n{level}/{territory}/v/{variable}/p/{encoded_period}"
    for cid, cats in classifications:
        path += f"/c{cid}/{cats}"
    status, body = get(http, f"{base}{path}", also=(NOT_FOUND, BAD_REQUEST))
    if status == BAD_REQUEST:
        raise RefError(kind="invalid_input")
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    return {"returns": _parse_body(body)}
