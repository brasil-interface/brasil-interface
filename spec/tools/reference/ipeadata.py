"""Reference client for ipeadata (domains/ipeadata/rules.pt-br.md), run against recorded fixtures."""

import datetime as dt
import re
from decimal import Decimal
from typing import Any, cast
from urllib.parse import quote

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, decimal_text, trim
from ptax import value_list

INT32_MIN = -(2**31)
INT32_MAX = 2**31 - 1
MAX_EXP = 324
DEFAULT_BASE = "https://www.ipeadata.gov.br"
API_PREFIX = "/api/odata4"
DECIMAL_RE = re.compile(r"^(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$")
DATE_PREFIX_RE = re.compile(r"^([0-9]{4}-[0-9]{2}-[0-9]{2})(?:\Z|T)")


def series_code_of(raw: object) -> str:
    """ipeadata.R1: valid string of at most 256 code points before trim, trimmed, not empty; case is kept."""
    if not isinstance(raw, str):
        raise RefError(kind="invalid_input")
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_input") from None
    text = trim(raw)
    if text == "":
        raise RefError(kind="invalid_argument")
    return text


def encode_literal(value: str) -> str:
    """ipeadata.R2: double single quotes for OData literal, then UTF-8 RFC 3986 percent-encode."""
    return quote(value.replace("'", "''"), safe="-._~")


def present(row: dict[str, Any], name: str) -> object:
    """ipeadata.R3/R4: a key the reply omits is upstream."""
    if name not in row:
        raise RefError(kind="upstream")
    return row[name]


def req_str(row: dict[str, Any], name: str) -> str:
    """Return a required string field or raise upstream."""
    v = present(row, name)
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def opt_str(row: dict[str, Any], name: str) -> str | None:
    """Return an optional string field (null -> None) or raise upstream."""
    v = present(row, name)
    if v is None:
        return None
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def opt_bool(row: dict[str, Any], name: str) -> bool | None:
    """Return an optional boolean field (null -> None) or raise upstream."""
    v = present(row, name)
    if v is None:
        return None
    if not isinstance(v, bool):
        raise RefError(kind="upstream")
    return v


def req_int32(row: dict[str, Any], name: str) -> int:
    """Return a required Edm.Int32 field or raise upstream."""
    v = present(row, name)
    text = decimal_text(v)
    if not re.fullmatch(r"0|-?[1-9][0-9]{0,9}", text):  # int() raises above 4300 digits
        raise RefError(kind="upstream")
    n = int(text)
    if n < INT32_MIN or n > INT32_MAX:
        raise RefError(kind="upstream")
    return n


def plain_decimal(v: object) -> str | None:
    """ipeadata.R4 / DEC-530: expand JSON number (including e/E with |exp| <= 324) to plain decimal text."""
    if v is None:
        return None
    if isinstance(v, bool) or not isinstance(v, int | Decimal):
        raise RefError(kind="upstream")
    raw = str(v)
    m = DECIMAL_RE.fullmatch(raw)
    if not m:
        raise RefError(kind="upstream")
    sign, int_part, frac_part, exp_str = m.groups()
    frac = frac_part or ""
    exp = int(exp_str) if exp_str is not None else 0
    if abs(exp) > MAX_EXP:
        raise RefError(kind="upstream")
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
    if out == "0":
        return "0"
    return f"{sign}{out}"


def iso_date_prefix(raw: object) -> str:
    """Return the validated YYYY-MM-DD prefix of an ISO date or DateTimeOffset string."""
    if not isinstance(raw, str):
        raise RefError(kind="upstream")
    m = DATE_PREFIX_RE.match(raw)
    if not m:
        raise RefError(kind="upstream")
    try:
        return dt.date.fromisoformat(m.group(1)).isoformat()
    except ValueError:
        raise RefError(kind="upstream") from None


def metadata_of(item: object) -> dict[str, Any]:
    """Parse one Metadados row into a SeriesMetadata dict (ipeadata.R3)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "code": req_str(row, "SERCODIGO"),
        "name": opt_str(row, "SERNOME"),
        "comment": opt_str(row, "SERCOMENTARIO"),
        "updatedAt": opt_str(row, "SERATUALIZACAO"),
        "base": opt_str(row, "BASNOME"),
        "sourceAcronym": opt_str(row, "FNTSIGLA"),
        "sourceName": opt_str(row, "FNTNOME"),
        "sourceUrl": opt_str(row, "FNTURL"),
        "frequency": opt_str(row, "PERNOME"),
        "unit": opt_str(row, "UNINOME"),
        "multiplier": opt_str(row, "MULNOME"),
        "status": opt_str(row, "SERSTATUS"),
        "themeCode": req_int32(row, "TEMCODIGO"),
        "countryCode": opt_str(row, "PAICODIGO"),
        "numeric": opt_bool(row, "SERNUMERICA"),
    }


def value_of(item: object) -> dict[str, Any]:
    """Parse one Valor row into a SeriesValue dict (ipeadata.R4)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "code": req_str(row, "SERCODIGO"),
        "date": iso_date_prefix(present(row, "VALDATA")),
        "value": plain_decimal(present(row, "VALVALOR")),
        "territoryLevel": req_str(row, "NIVNOME"),
        "territoryCode": req_str(row, "TERCODIGO"),
    }


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object]:
    """Answer one ipeadata case (options, then seriesCode: R8)."""
    del contract
    op = case["fn"].split(".")[1]
    a = case["args"]
    opts: dict[str, Any] = case.get("options") or {}
    base = base_url(opts, DEFAULT_BASE)
    code = encode_literal(series_code_of(a[0]))
    if op == "getMetadata":
        url = f"{base}{API_PREFIX}/Metadados('{code}')"
        status, body = get(http, url, also=(NOT_FOUND,))
        if status == NOT_FOUND:
            raise RefError(kind="not_found")
        rows = value_list(body)
        if not rows:
            return {"returns": None}
        if len(rows) != 1:
            raise RefError(kind="upstream")
        return {"returns": metadata_of(rows[0])}
    url = f"{base}{API_PREFIX}/ValoresSerie(SERCODIGO='{code}')"
    status, body = get(http, url, also=(NOT_FOUND,))
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    return {"returns": [value_of(item) for item in value_list(body)]}
