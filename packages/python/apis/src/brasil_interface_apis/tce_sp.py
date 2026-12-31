# Copyright 2023-2026 Pietro Bondioli
"""TCE-SP Transparência API client: municipalities and monthly revenues (tceSp.R1 to R8).

Monetary amounts (`amount`) stay verbatim in Brazilian format (e.g. ``"3.792,38"``).
"""

import re
from dataclasses import dataclass
from typing import Final, cast

from brasil_interface_apis._text import trim, within_cap
from brasil_interface_apis.errors import BrasilInterfaceApiError, bad_argument
from brasil_interface_apis.http import client_of, get_json, items_of, mismatch, object_of

__all__ = [
    "Revenue",
    "RevenueQuery",
    "TceSpMunicipality",
    "list_municipalities",
    "list_revenues",
]

_BASE_URL: Final = "https://transparencia.tce.sp.gov.br"
_SLUG_RE: Final = re.compile(r"[A-Za-z0-9]+(-[A-Za-z0-9]+)*")
_YEAR_MIN: Final = 2014
_YEAR_MAX: Final = 2100
_MONTH_MIN: Final = 1
_MONTH_MAX: Final = 12


@dataclass(frozen=True, slots=True)
class TceSpMunicipality:
    """A São Paulo municipality audited by TCE-SP."""

    slug: str
    name: str


@dataclass(frozen=True, slots=True)
class RevenueQuery:
    """Input record for `list_revenues` (tceSp.R2, DEC-682)."""

    municipality: str
    year: int
    month: int


@dataclass(frozen=True, slots=True)
class Revenue:
    """One monthly municipal revenue row from TCE-SP.

    `amount` stays verbatim in Brazilian format (e.g. ``"3.792,38"``), without numeric conversion.
    """

    agency: str
    month: str
    source: str
    application: str
    heading: str
    subheading: str
    amount: str


def _bad_query(fn: str, field: str, message: str) -> BrasilInterfaceApiError:
    return bad_argument(fn, field, "tceSp.R2", message)


def _validate_municipality(fn: str, raw: object) -> str:
    if not isinstance(raw, str):
        raise _bad_query(fn, "municipality", "municipality must be a string")
    if not within_cap(raw):
        raise _bad_query(fn, "municipality", "municipality exceeds 256 code points")
    slug = trim(raw)
    if _SLUG_RE.fullmatch(slug) is None:
        raise _bad_query(fn, "municipality", "municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$")
    return slug.lower()


def _validate_int_range(fn: str, raw: object, field: str, lo: int, hi: int) -> int:
    if isinstance(raw, bool) or not isinstance(raw, int):
        raise _bad_query(fn, field, f"{field} must be an integer")
    if raw < lo or raw > hi:
        raise _bad_query(fn, field, f"{field} must be between {lo} and {hi}")
    return raw


def _text(fn: str, raw: dict[str, object], key: str) -> str:
    value = raw.get(key)
    if not isinstance(value, str):
        raise mismatch(fn)
    return value


def _municipality_of(fn: str, raw: dict[str, object]) -> TceSpMunicipality:
    return TceSpMunicipality(_text(fn, raw, "municipio"), _text(fn, raw, "municipio_extenso"))


def _revenue_of(fn: str, raw: dict[str, object]) -> Revenue:
    return Revenue(
        agency=_text(fn, raw, "orgao"),
        month=_text(fn, raw, "mes"),
        source=_text(fn, raw, "ds_fonte_recurso"),
        application=_text(fn, raw, "ds_cd_aplicacao_fixo"),
        heading=_text(fn, raw, "ds_alinea"),
        subheading=_text(fn, raw, "ds_subalinea"),
        amount=_text(fn, raw, "vl_arrecadacao"),
    )


def list_municipalities(
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[TceSpMunicipality]:
    """Return São Paulo municipalities audited by TCE-SP, sorted ascending by `slug`."""
    fn = "tceSp.listMunicipalities"
    client = client_of(fn, _BASE_URL, base_url=base_url, timeout=timeout, user_agent=user_agent)
    body = get_json(client, "/api/json/municipios")
    rows = [_municipality_of(fn, object_of(fn, item)) for item in items_of(fn, body)]
    rows.sort(key=lambda m: m.slug)
    return rows


def list_revenues(
    query: RevenueQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[Revenue]:
    """Return monthly revenues for a TCE-SP municipality in server order.

    `amount` stays verbatim in Brazilian format (e.g. ``"3.792,38"``), without numeric conversion.
    """
    fn = "tceSp.listRevenues"
    client = client_of(fn, _BASE_URL, base_url=base_url, timeout=timeout, user_agent=user_agent)
    if not isinstance(cast("object", query), RevenueQuery):
        raise _bad_query(fn, "query", "query must be a RevenueQuery")
    municipality = _validate_municipality(fn, query.municipality)
    year = _validate_int_range(fn, query.year, "year", _YEAR_MIN, _YEAR_MAX)
    month = _validate_int_range(fn, query.month, "month", _MONTH_MIN, _MONTH_MAX)
    body = get_json(client, f"/api/json/receitas/{municipality}/{year}/{month}")
    return [_revenue_of(fn, object_of(fn, item)) for item in items_of(fn, body)]
