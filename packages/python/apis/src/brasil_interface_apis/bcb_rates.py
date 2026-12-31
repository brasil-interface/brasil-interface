# Copyright 2023-2026 Pietro Bondioli
"""Banco Central Olinda taxaJuros v2: home-loan monthly, daily rates, and daily periods."""

import re
import urllib.parse
from dataclasses import dataclass
from datetime import date
from typing import Final

from brasil_interface_apis._decimal import count_of, decimal_of
from brasil_interface_apis._text import check_text, trim, within_cap
from brasil_interface_apis.errors import (
    ApiErrorKind,
    BrasilInterfaceApiError,
    bad_argument,
    bad_input,
)
from brasil_interface_apis.http import (
    NOT_FOUND_STATUS,
    client_of,
    field_of,
    get,
    items_of,
    json_of,
    object_of,
    text_field,
)

__all__ = [
    "DailyPeriod",
    "DailyRate",
    "DailyRatePage",
    "DailyRatesQuery",
    "HomeLoanRate",
    "HomeLoanRatePage",
    "HomeLoanRatesQuery",
    "list_daily_periods",
    "list_daily_rates",
    "list_home_loan_rates",
]

_FN_HOME: Final = "bcbRates.listHomeLoanRates"
_FN_DAILY: Final = "bcbRates.listDailyRates"
_FN_PERIODS: Final = "bcbRates.listDailyPeriods"
_BASE_URL: Final = "https://olinda.bcb.gov.br"
_HOME_PATH: Final = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes"
_DAILY_PATH: Final = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo"
_PERIODS_PATH: Final = "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas"
_PAGE_SIZE: Final = 100
_MAX_PAGE: Final = 10_000_000
_YEAR_MONTH_RE: Final = re.compile(r"^[0-9]{4}-(0[1-9]|1[0-2])$")
_ISO_DATE_RE: Final = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")


@dataclass(frozen=True, slots=True)
class HomeLoanRatesQuery:
    """Query parameters for list_home_loan_rates (bcbRates.R1 to R3)."""

    year_month: str
    modality: str | None = None
    page: int | None = None


@dataclass(frozen=True, slots=True)
class HomeLoanRate:
    """One monthly home-loan rate row from Olinda taxaJuros v2 (bcbRates.R5)."""

    year_month: str
    month_label: str
    modality: str
    position: int
    institution: str
    cnpj8: str
    rate_per_month: str
    rate_per_year: str


@dataclass(frozen=True, slots=True)
class HomeLoanRatePage:
    """One page of up to 100 monthly home-loan interest rates (bcbRates.R5)."""

    items: list[HomeLoanRate]
    has_more: bool


@dataclass(frozen=True, slots=True)
class DailyRatesQuery:
    """Query parameters for list_daily_rates (bcbRates.R2, R3, R9)."""

    start_date: str
    segment: str | None = None
    modality: str | None = None
    page: int | None = None


@dataclass(frozen=True, slots=True)
class DailyRate:
    """One daily interest rate row from Olinda taxaJuros v2 (bcbRates.R10)."""

    start_date: str
    end_date: str
    segment: str
    modality: str
    position: int
    institution: str
    cnpj8: str
    rate_per_month: str
    rate_per_year: str


@dataclass(frozen=True, slots=True)
class DailyRatePage:
    """One page of up to 100 daily interest rates (bcbRates.R10)."""

    items: list[DailyRate]
    has_more: bool


@dataclass(frozen=True, slots=True)
class DailyPeriod:
    """One available daily period returned by list_daily_periods (bcbRates.R11)."""

    start_date: str
    end_date: str


def _check_text(fn: str, field: str, rule: str, value: object) -> str:
    if not isinstance(value, str):
        raise bad_input(fn, field, rule, f"{field} must be a string")
    if not within_cap(value):
        raise bad_argument(fn, field, rule, f"{field} is longer than 256 code points")
    check_text(fn, field, value)
    text = trim(value)
    if not text:
        raise bad_argument(fn, field, rule, f"{field} is empty")
    return text


def _check_page(fn: str, raw_page: object) -> int:
    if raw_page is None:
        return 1
    if isinstance(raw_page, bool) or not isinstance(raw_page, int):
        raise bad_argument(fn, "page", "bcbRates.R3", "page must be an integer")
    if raw_page < 1 or raw_page > _MAX_PAGE:
        msg = f"page must be between 1 and {_MAX_PAGE}"
        raise bad_argument(fn, "page", "bcbRates.R3", msg)
    return raw_page


def _check_iso_date(fn: str, value: object) -> str:
    text = _check_text(fn, "startDate", "bcbRates.R9", value)
    if not _ISO_DATE_RE.fullmatch(text):
        raise bad_argument(fn, "startDate", "bcbRates.R9", "startDate must match YYYY-MM-DD")
    try:
        date.fromisoformat(text)
    except ValueError:
        raise bad_argument(
            fn,
            "startDate",
            "bcbRates.R9",
            "startDate must be a real date",
        ) from None
    return text


def _odata_literal(value: str) -> str:
    return urllib.parse.quote(value.replace("'", "''"), safe="")


def _fetch_values(
    fn: str,
    path: str,
    client: object,
) -> list[object]:
    reply = get(client, path)  # type: ignore[arg-type]
    if reply.status == NOT_FOUND_STATUS:
        msg = f"{fn}: HTTP 404"
        raise BrasilInterfaceApiError(ApiErrorKind.NOT_FOUND, fn, msg, rule="bcbRates.R6")
    return items_of(fn, field_of(fn, object_of(fn, json_of(reply.text)), "value"))


def _home_loan_rate_of(item: object) -> HomeLoanRate:
    raw = object_of(_FN_HOME, item)
    return HomeLoanRate(
        year_month=text_field(_FN_HOME, raw, "anoMes"),
        month_label=text_field(_FN_HOME, raw, "Mes"),
        modality=text_field(_FN_HOME, raw, "Modalidade"),
        position=count_of(_FN_HOME, raw, "Posicao"),
        institution=text_field(_FN_HOME, raw, "InstituicaoFinanceira"),
        cnpj8=text_field(_FN_HOME, raw, "cnpj8"),
        rate_per_month=decimal_of(_FN_HOME, raw, "TaxaJurosAoMes"),
        rate_per_year=decimal_of(_FN_HOME, raw, "TaxaJurosAoAno"),
    )


def _daily_rate_of(item: object) -> DailyRate:
    raw = object_of(_FN_DAILY, item)
    return DailyRate(
        start_date=text_field(_FN_DAILY, raw, "InicioPeriodo"),
        end_date=text_field(_FN_DAILY, raw, "FimPeriodo"),
        segment=text_field(_FN_DAILY, raw, "Segmento"),
        modality=text_field(_FN_DAILY, raw, "Modalidade"),
        position=count_of(_FN_DAILY, raw, "Posicao"),
        institution=text_field(_FN_DAILY, raw, "InstituicaoFinanceira"),
        cnpj8=text_field(_FN_DAILY, raw, "cnpj8"),
        rate_per_month=decimal_of(_FN_DAILY, raw, "TaxaJurosAoMes"),
        rate_per_year=decimal_of(_FN_DAILY, raw, "TaxaJurosAoAno"),
    )


def _check_query_instance[T](fn: str, value: object, cls: type[T]) -> T:
    if not isinstance(value, cls):
        raise bad_argument(fn, "query", "bcbRates.R1", f"query must be a {cls.__name__}")
    return value


def list_home_loan_rates(
    query: HomeLoanRatesQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> HomeLoanRatePage:
    """Return one page of up to 100 monthly home-loan average rates (not a credit offer)."""
    client = client_of(_FN_HOME, _BASE_URL, base_url, timeout, user_agent)
    checked = _check_query_instance(_FN_HOME, query, HomeLoanRatesQuery)
    year_month = _check_text(_FN_HOME, "yearMonth", "bcbRates.R1", checked.year_month)
    if not _YEAR_MONTH_RE.fullmatch(year_month):
        raise bad_argument(_FN_HOME, "yearMonth", "bcbRates.R1", "yearMonth must match YYYY-MM")
    modality = (
        None
        if checked.modality is None
        else _check_text(_FN_HOME, "modality", "bcbRates.R2", checked.modality)
    )
    page = _check_page(_FN_HOME, checked.page)
    filt = f"anoMes%20eq%20%27{_odata_literal(year_month)}%27"
    if modality is not None:
        filt += f"%20and%20Modalidade%20eq%20%27{_odata_literal(modality)}%27"
    skip = (page - 1) * _PAGE_SIZE
    path = f"{_HOME_PATH}?$filter={filt}&$top={_PAGE_SIZE + 1}&$skip={skip}&$format=json"
    items = [_home_loan_rate_of(row) for row in _fetch_values(_FN_HOME, path, client)]
    return HomeLoanRatePage(items=items[:_PAGE_SIZE], has_more=len(items) > _PAGE_SIZE)


def list_daily_rates(
    query: DailyRatesQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> DailyRatePage:
    """Return one page of up to 100 daily average interest rates (not a credit offer)."""
    client = client_of(_FN_DAILY, _BASE_URL, base_url, timeout, user_agent)
    checked = _check_query_instance(_FN_DAILY, query, DailyRatesQuery)
    start_date = _check_iso_date(_FN_DAILY, checked.start_date)
    segment = (
        None
        if checked.segment is None
        else _check_text(_FN_DAILY, "segment", "bcbRates.R9", checked.segment)
    )
    modality = (
        None
        if checked.modality is None
        else _check_text(_FN_DAILY, "modality", "bcbRates.R2", checked.modality)
    )
    page = _check_page(_FN_DAILY, checked.page)
    filt = f"InicioPeriodo%20eq%20%27{_odata_literal(start_date)}%27"
    if segment is not None:
        filt += f"%20and%20Segmento%20eq%20%27{_odata_literal(segment)}%27"
    if modality is not None:
        filt += f"%20and%20Modalidade%20eq%20%27{_odata_literal(modality)}%27"
    skip = (page - 1) * _PAGE_SIZE
    path = f"{_DAILY_PATH}?$filter={filt}&$top={_PAGE_SIZE + 1}&$skip={skip}&$format=json"
    items = [_daily_rate_of(row) for row in _fetch_values(_FN_DAILY, path, client)]
    return DailyRatePage(items=items[:_PAGE_SIZE], has_more=len(items) > _PAGE_SIZE)


def list_daily_periods(
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[DailyPeriod]:
    """Return available daily periods (newest first) to query list_daily_rates."""
    client = client_of(_FN_PERIODS, _BASE_URL, base_url, timeout, user_agent)
    path = (
        f"{_PERIODS_PATH}?$filter=tipoModalidade%20eq%20%27D%27"
        "&$orderby=inicioPeriodo%20desc&$format=json"
    )
    out: list[DailyPeriod] = []
    for item in _fetch_values(_FN_PERIODS, path, client):
        raw = object_of(_FN_PERIODS, item)
        out.append(
            DailyPeriod(
                start_date=text_field(_FN_PERIODS, raw, "inicioPeriodo"),
                end_date=text_field(_FN_PERIODS, raw, "fimPeriodo"),
            ),
        )
    return out
