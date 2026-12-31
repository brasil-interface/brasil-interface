"""Reference client for bcbRates (home-loan monthly, daily rates, daily periods), run against synthetic fixtures."""

import re
from datetime import date
from typing import Any, cast
from urllib.parse import quote

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, decimal_text, is_digits, trim
from ptax import value_list

BASE = "https://olinda.bcb.gov.br"
HOME_LOAN_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes"
DAILY_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo"
PERIODS_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas"
PAGE_SIZE = 100
MAX_PAGE = 10_000_000
WHOLE_MAX = 2**53 - 1
YEAR_MONTH_RE = re.compile(r"^[0-9]{4}-(0[1-9]|1[0-2])$")
ISO_DATE_RE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
HOME_LOAN_KEYS = frozenset({"yearMonth", "modality", "page"})
DAILY_KEYS = frozenset({"startDate", "segment", "modality", "page"})


def _check_text(raw: object, *, required: bool) -> str | None:
    """Validate text length cap (C-NORM-8) before UTF-8 (DEC-345), then trim (C-NORM-2)."""
    if raw is None and not required:
        return None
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


def _check_page(raw_page: object) -> int:
    """Validate optional page integer in 1..10_000_000 (bcbRates.R3, DEC-562)."""
    if raw_page is None:
        return 1
    if isinstance(raw_page, bool) or not isinstance(raw_page, int) or raw_page < 1 or raw_page > MAX_PAGE:
        raise RefError(kind="invalid_argument")
    return raw_page


def _check_iso_date(raw: object) -> str:
    """Validate required ISO calendar date YYYY-MM-DD (bcbRates.R9, DEC-562)."""
    text = _check_text(raw, required=True)
    if text is None or not ISO_DATE_RE.fullmatch(text):
        raise RefError(kind="invalid_argument")
    try:
        date.fromisoformat(text)
    except ValueError:
        raise RefError(kind="invalid_argument") from None
    return text


def _require_query(raw: object, allowed: frozenset[str]) -> dict[str, Any]:
    """Ensure query is a dict containing only allowed keys (C-OPT-1)."""
    if not isinstance(raw, dict):
        raise RefError(kind="invalid_argument")
    query = cast("dict[str, Any]", raw)
    for key in query:
        if key not in allowed:
            raise RefError(kind="invalid_argument")
    return query


def _require(row: dict[str, Any], name: str) -> object:
    """Return a required key from a row dict, or raise upstream."""
    if name not in row:
        raise RefError(kind="upstream")
    return row[name]


def _require_str(row: dict[str, Any], name: str) -> str:
    """Return a required string field from a row dict, or raise upstream."""
    value = _require(row, name)
    if not isinstance(value, str):
        raise RefError(kind="upstream")
    return value


def _require_count(row: dict[str, Any], name: str) -> int:
    """Return a required whole-number count from 0 to 2^53 - 1, or raise upstream."""
    text = decimal_text(_require(row, name))
    if not is_digits(text) or int(text) > WHOLE_MAX:
        raise RefError(kind="upstream")
    return int(text)


def _odata_literal(value: str) -> str:
    """Escape single quotes by doubling, then RFC 3986 percent-encode."""
    return quote(value.replace("'", "''"), safe="")


def _home_loan_rate_of(item: object) -> dict[str, Any]:
    """Map one TaxaJurosMensal row to HomeLoanRate (bcbRates.R5)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "yearMonth": _require_str(row, "anoMes"),
        "monthLabel": _require_str(row, "Mes"),
        "modality": _require_str(row, "Modalidade"),
        "position": _require_count(row, "Posicao"),
        "institution": _require_str(row, "InstituicaoFinanceira"),
        "cnpj8": _require_str(row, "cnpj8"),
        "ratePerMonth": decimal_text(_require(row, "TaxaJurosAoMes")),
        "ratePerYear": decimal_text(_require(row, "TaxaJurosAoAno")),
    }


def _daily_rate_of(item: object) -> dict[str, Any]:
    """Map one TaxaJurosDiaria row to DailyRate (bcbRates.R10)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "startDate": _require_str(row, "InicioPeriodo"),
        "endDate": _require_str(row, "FimPeriodo"),
        "segment": _require_str(row, "Segmento"),
        "modality": _require_str(row, "Modalidade"),
        "position": _require_count(row, "Posicao"),
        "institution": _require_str(row, "InstituicaoFinanceira"),
        "cnpj8": _require_str(row, "cnpj8"),
        "ratePerMonth": decimal_text(_require(row, "TaxaJurosAoMes")),
        "ratePerYear": decimal_text(_require(row, "TaxaJurosAoAno")),
    }


def _daily_period_of(item: object) -> dict[str, Any]:
    """Map one ConsultaDatas row to DailyPeriod (bcbRates.R11)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "startDate": _require_str(row, "inicioPeriodo"),
        "endDate": _require_str(row, "fimPeriodo"),
    }


def _get_values(http: Http, url: str) -> list[object]:
    """Execute GET expecting 200 JSON {value: [...]} or 404 -> not_found."""
    status, body = get(http, url, also=(NOT_FOUND,))
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    return value_list(body)


def _answer_home_loan(base: str, arg: object, http: Http) -> dict[str, object]:
    query = _require_query(arg, HOME_LOAN_KEYS)
    ym = _check_text(query.get("yearMonth"), required=True)
    if ym is None or not YEAR_MONTH_RE.fullmatch(ym):
        raise RefError(kind="invalid_argument")
    modality = _check_text(query.get("modality"), required=False)
    page = _check_page(query.get("page"))
    filt = f"anoMes%20eq%20%27{_odata_literal(ym)}%27"
    if modality is not None:
        filt += f"%20and%20Modalidade%20eq%20%27{_odata_literal(modality)}%27"
    skip = (page - 1) * PAGE_SIZE
    url = f"{base}{HOME_LOAN_PATH}?$filter={filt}&$top={PAGE_SIZE + 1}&$skip={skip}&$format=json"
    rows = [_home_loan_rate_of(item) for item in _get_values(http, url)]
    return {"returns": {"items": rows[:PAGE_SIZE], "hasMore": len(rows) > PAGE_SIZE}}


def _answer_daily(base: str, arg: object, http: Http) -> dict[str, object]:
    query = _require_query(arg, DAILY_KEYS)
    start_date = _check_iso_date(query.get("startDate"))
    segment = _check_text(query.get("segment"), required=False)
    modality = _check_text(query.get("modality"), required=False)
    page = _check_page(query.get("page"))
    filt = f"InicioPeriodo%20eq%20%27{_odata_literal(start_date)}%27"
    if segment is not None:
        filt += f"%20and%20Segmento%20eq%20%27{_odata_literal(segment)}%27"
    if modality is not None:
        filt += f"%20and%20Modalidade%20eq%20%27{_odata_literal(modality)}%27"
    skip = (page - 1) * PAGE_SIZE
    url = f"{base}{DAILY_PATH}?$filter={filt}&$top={PAGE_SIZE + 1}&$skip={skip}&$format=json"
    rows = [_daily_rate_of(item) for item in _get_values(http, url)]
    return {"returns": {"items": rows[:PAGE_SIZE], "hasMore": len(rows) > PAGE_SIZE}}


def _answer_daily_periods(base: str, http: Http) -> dict[str, object]:
    url = f"{base}{PERIODS_PATH}?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json"
    return {"returns": [_daily_period_of(item) for item in _get_values(http, url)]}


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object]:
    """Answer one bcbRates case (options first: R8)."""
    del contract
    opts: dict[str, Any] = case.get("options") or {}
    base = base_url(opts, BASE)
    fn = case["fn"]
    if fn == "bcbRates.listHomeLoanRates":
        return _answer_home_loan(base, case["args"][0], http)
    if fn == "bcbRates.listDailyRates":
        return _answer_daily(base, case["args"][0], http)
    return _answer_daily_periods(base, http)
