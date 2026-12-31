"""Reference client for tceSp.* (domains/tceSp/rules.pt-br.md), run against synthetic fixtures."""

import re
from typing import Any, cast

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, trim

DEFAULT_BASE = "https://transparencia.tce.sp.gov.br"
SLUG_RE = re.compile(r"^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$")
YEAR_MIN, YEAR_MAX = 2014, 2100
MONTH_MIN, MONTH_MAX = 1, 12
QUERY_FIELDS = frozenset(["municipality", "year", "month"])


def _query_obj(raw: object) -> dict[str, Any]:
    if not isinstance(raw, dict):
        raise RefError(kind="invalid_argument")
    q = cast("dict[str, Any]", raw)
    for key in q:
        if key not in QUERY_FIELDS:
            raise RefError(kind="invalid_argument")
    return q


def _slug(raw: object) -> str:
    if not isinstance(raw, str):
        raise RefError(kind="invalid_argument")
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_argument") from None
    s = trim(raw)
    if not SLUG_RE.fullmatch(s):
        raise RefError(kind="invalid_argument")
    return s.lower()


def _int_range(raw: object, lo: int, hi: int) -> int:
    if isinstance(raw, bool) or not isinstance(raw, int):
        raise RefError(kind="invalid_argument")
    if raw < lo or raw > hi:
        raise RefError(kind="invalid_argument")
    return raw


def _req_str(row: dict[str, Any], key: str) -> str:
    if key not in row:
        raise RefError(kind="upstream")
    v = row[key]
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def _municipality(row: object) -> dict[str, str]:
    if not isinstance(row, dict):
        raise RefError(kind="upstream")
    d = cast("dict[str, Any]", row)
    return {
        "slug": _req_str(d, "municipio"),
        "name": _req_str(d, "municipio_extenso"),
    }


def _revenue(row: object) -> dict[str, str]:
    if not isinstance(row, dict):
        raise RefError(kind="upstream")
    d = cast("dict[str, Any]", row)
    return {
        "agency": _req_str(d, "orgao"),
        "month": _req_str(d, "mes"),
        "source": _req_str(d, "ds_fonte_recurso"),
        "application": _req_str(d, "ds_cd_aplicacao_fixo"),
        "heading": _req_str(d, "ds_alinea"),
        "subheading": _req_str(d, "ds_subalinea"),
        "amount": _req_str(d, "vl_arrecadacao"),
    }


def _fetch_list(http: Http, url: str) -> list[Any]:
    status, body = get(http, url)
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    if not isinstance(body, list):
        raise RefError(kind="upstream")
    return body


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object] | None:
    """Answer one tceSp case against synthetic recorded fixtures."""
    op = case["fn"].split(".")[1]
    args = case["args"]
    base = base_url(case.get("options") or {}, DEFAULT_BASE)
    if op == "listMunicipalities":
        url = contract["functions"][op]["request"]["url"].replace("{baseUrl}", base)
        rows = [_municipality(item) for item in _fetch_list(http, url)]
        rows.sort(key=lambda m: m["slug"])
        return {"returns": rows}
    if op == "listRevenues":
        q = _query_obj(args[0])
        municipality = _slug(q.get("municipality"))
        year = _int_range(q.get("year"), YEAR_MIN, YEAR_MAX)
        month = _int_range(q.get("month"), MONTH_MIN, MONTH_MAX)
        url = (
            contract["functions"][op]["request"]["url"]
            .replace("{baseUrl}", base)
            .replace("{municipality}", municipality)
            .replace("{year}", str(year))
            .replace("{month}", str(month))
        )
        rows = [_revenue(item) for item in _fetch_list(http, url)]
        return {"returns": rows}
    return None
