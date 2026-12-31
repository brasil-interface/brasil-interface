# Copyright 2023-2026 Pietro Bondioli
"""ANEEL Dados Abertos CKAN v3 client (aneel.R1 to R9)."""

import urllib.parse
from dataclasses import dataclass
from typing import Final

from brasil_interface_apis._decimal import count_of
from brasil_interface_apis._isodate import parse_day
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
    mismatch,
    object_of,
    text_field,
    text_or_null,
)

__all__ = [
    "AneelDatasetPage",
    "AneelDatasetSearchQuery",
    "AneelDatasetSummary",
    "TariffFlag",
    "TariffFlagPage",
    "list_tariff_flags",
    "search_datasets",
]

_BASE_URL: Final = "https://dadosabertos.aneel.gov.br"
_RESOURCE_ID: Final = "0591b8f6-fe54-437b-b72b-1aa2efd46e42"
_FLAG_PAGE_SIZE: Final = 50
_DATASET_PAGE_SIZE: Final = 20
_MAX_PAGE: Final = 1_000_000
_FLAGS_FN: Final = "aneel.listTariffFlags"
_DATASETS_FN: Final = "aneel.searchDatasets"


@dataclass(frozen=True, slots=True)
class TariffFlag:
    """One activated electricity tariff flag record (aneel.R3)."""

    id: int
    generated_date: str
    competence_date: str
    flag_name: str
    additional_value: str


@dataclass(frozen=True, slots=True)
class TariffFlagPage:
    """One page of tariff flags (aneel.R3)."""

    items: list[TariffFlag]
    has_more: bool


@dataclass(frozen=True, slots=True)
class AneelDatasetSearchQuery:
    """Search query for ANEEL datasets (aneel.R4)."""

    query: str
    page: int | None = None


@dataclass(frozen=True, slots=True)
class AneelDatasetSummary:
    """One public ANEEL dataset summary (aneel.R6)."""

    id: str
    name: str
    title: str
    notes: str | None
    organization: str | None
    resource_count: int
    modified_at: str | None
    license_title: str | None


@dataclass(frozen=True, slots=True)
class AneelDatasetPage:
    """One page of dataset summaries (aneel.R6)."""

    items: list[AneelDatasetSummary]
    has_more: bool


def _page_of(fn: str, value: object) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or not (1 <= value <= _MAX_PAGE):
        raise bad_argument(fn, "page", "aneel.R1", "page must be an integer from 1 to 1000000")
    return value


def _query_text_of(fn: str, value: object) -> str:
    if not isinstance(value, str):
        raise bad_input(fn, "query", "aneel.R4", "query must be a string")
    if not within_cap(value):
        raise bad_argument(fn, "query", "aneel.R4", "query is longer than 256 code points")
    check_text(fn, "query", value)
    text = trim(value)
    if not text:
        raise bad_argument(fn, "query", "aneel.R4", "query is empty")
    return text


def _envelope_of(fn: str, text: str) -> dict[str, object]:
    body = object_of(fn, json_of(text))
    if body.get("success") is not True:
        raise mismatch(fn)
    return object_of(fn, field_of(fn, body, "result"))


def _iso_date(fn: str, raw: dict[str, object], key: str) -> str:
    value = text_field(fn, raw, key)
    if parse_day(value) is None:
        raise mismatch(fn)
    return value


def _tariff_flag_of(fn: str, item: object) -> TariffFlag:
    raw = object_of(fn, item)
    return TariffFlag(
        id=count_of(fn, raw, "_id"),
        generated_date=_iso_date(fn, raw, "DatGeracaoConjuntoDados"),
        competence_date=_iso_date(fn, raw, "DatCompetencia"),
        flag_name=text_field(fn, raw, "NomBandeiraAcionada"),
        additional_value=text_field(fn, raw, "VlrAdicionalBandeira"),
    )


def _organization_of(fn: str, raw: dict[str, object]) -> str | None:
    org = field_of(fn, raw, "organization")
    if org is None:
        return None
    return text_or_null(fn, object_of(fn, org), "title")


def _dataset_summary_of(fn: str, item: object) -> AneelDatasetSummary:
    raw = object_of(fn, item)
    return AneelDatasetSummary(
        id=text_field(fn, raw, "id"),
        name=text_field(fn, raw, "name"),
        title=text_field(fn, raw, "title"),
        notes=text_or_null(fn, raw, "notes"),
        organization=_organization_of(fn, raw),
        resource_count=count_of(fn, raw, "num_resources"),
        modified_at=text_or_null(fn, raw, "metadata_modified"),
        license_title=text_or_null(fn, raw, "license_title"),
    )


def list_tariff_flags(
    page: int = 1,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> TariffFlagPage:
    """Return one page of ANEEL activated electricity tariff flags (50 per page)."""
    client = client_of(_FLAGS_FN, _BASE_URL, base_url, timeout, user_agent)
    valid_page = _page_of(_FLAGS_FN, page)
    offset = (valid_page - 1) * _FLAG_PAGE_SIZE
    path = (
        f"/api/3/action/datastore_search"
        f"?resource_id={_RESOURCE_ID}&limit={_FLAG_PAGE_SIZE}&offset={offset}"
    )
    reply = get(client, path)
    if reply.status == NOT_FOUND_STATUS:
        msg = f"{_FLAGS_FN}: HTTP 404"
        raise BrasilInterfaceApiError(ApiErrorKind.NOT_FOUND, _FLAGS_FN, msg, rule="aneel.R7")
    result = _envelope_of(_FLAGS_FN, reply.text)
    total = count_of(_FLAGS_FN, result, "total")
    rows = items_of(_FLAGS_FN, field_of(_FLAGS_FN, result, "records"))
    items = [_tariff_flag_of(_FLAGS_FN, row) for row in rows]
    return TariffFlagPage(items=items, has_more=offset + len(items) < total)


def _parse_query(fn: str, value: object) -> tuple[str, int]:
    if not isinstance(value, AneelDatasetSearchQuery):
        raise bad_argument(fn, "query", "aneel.R4", "query must be an AneelDatasetSearchQuery")
    text = _query_text_of(fn, value.query)
    page = 1 if value.page is None else _page_of(fn, value.page)
    return text, page


def search_datasets(
    query: AneelDatasetSearchQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> AneelDatasetPage:
    """Search public ANEEL datasets by text (20 results per page)."""
    client = client_of(_DATASETS_FN, _BASE_URL, base_url, timeout, user_agent)
    text, page = _parse_query(_DATASETS_FN, query)
    start = (page - 1) * _DATASET_PAGE_SIZE
    encoded = urllib.parse.quote(text, safe="")
    path = f"/api/3/action/package_search?q={encoded}&rows={_DATASET_PAGE_SIZE}&start={start}"
    reply = get(client, path)
    if reply.status == NOT_FOUND_STATUS:
        msg = f"{_DATASETS_FN}: HTTP 404"
        raise BrasilInterfaceApiError(ApiErrorKind.NOT_FOUND, _DATASETS_FN, msg, rule="aneel.R7")
    result = _envelope_of(_DATASETS_FN, reply.text)
    count = count_of(_DATASETS_FN, result, "count")
    rows = items_of(_DATASETS_FN, field_of(_DATASETS_FN, result, "results"))
    items = [_dataset_summary_of(_DATASETS_FN, row) for row in rows]
    return AneelDatasetPage(items=items, has_more=start + len(items) < count)
