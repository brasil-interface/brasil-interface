# Copyright 2023-2026 Pietro Bondioli
"""BNDES Dados Abertos CKAN v3 catalog client (bndes.R1 to R8)."""

import urllib.parse
from dataclasses import dataclass
from typing import Final, cast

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
)

__all__ = [
    "BndesDataset",
    "BndesDatasetPage",
    "BndesDatasetResource",
    "BndesDatasetSearchQuery",
    "BndesDatasetSummary",
    "get_dataset",
    "search_datasets",
]

_BASE_URL: Final = "https://dadosabertos.bndes.gov.br"
_PAGE_SIZE: Final = 20
_MAX_WHOLE: Final = 2**53 - 1
_MAX_PAGE: Final = _MAX_WHOLE // _PAGE_SIZE


@dataclass(frozen=True, slots=True)
class BndesDatasetSearchQuery:
    """Search parameters for BNDES CKAN datasets (bndes.R1)."""

    query: str
    page: int | None = None


@dataclass(frozen=True, slots=True)
class BndesDatasetSummary:
    """One dataset summary returned by `search_datasets` (bndes.R4)."""

    id: str
    name: str
    title: str
    notes: str | None
    link: str | None
    organization: str | None
    modified_at: str | None
    resource_count: int


@dataclass(frozen=True, slots=True)
class BndesDatasetPage:
    """One page of dataset search results (bndes.R4)."""

    items: list[BndesDatasetSummary]
    has_more: bool


@dataclass(frozen=True, slots=True)
class BndesDatasetResource:
    """One resource inside a BNDES dataset (bndes.R5)."""

    id: str
    name: str
    format: str
    resource_link: str | None
    description: str | None
    size: int | None
    last_modified: str | None


@dataclass(frozen=True, slots=True)
class BndesDataset:
    """Full dataset metadata returned by `get_dataset` (bndes.R5)."""

    id: str
    name: str
    title: str
    notes: str | None
    link: str | None
    organization: str | None
    license_title: str | None
    modified_at: str | None
    tags: list[str]
    resources: list[BndesDatasetResource]


def _clean_text(fn: str, field: str, rule: str, value: object, *, as_input: bool) -> str:
    err = bad_input if as_input else bad_argument
    if not isinstance(value, str):
        raise err(fn, field, rule, f"{field} must be a string")
    if not within_cap(value):
        raise bad_argument(fn, field, rule, f"{field} is longer than 256 code points")
    try:
        check_text(fn, field, value)
    except BrasilInterfaceApiError:
        if as_input:
            raise
        raise bad_argument(fn, field, rule, f"{field} is not valid text") from None
    text = trim(value)
    if not text:
        raise bad_argument(fn, field, rule, f"{field} is empty")
    return text


def _search_query(fn: str, query: object) -> tuple[str, int]:
    if not isinstance(query, BndesDatasetSearchQuery):
        raise bad_argument(fn, "query", "bndes.R1", "query must be a BndesDatasetSearchQuery")
    text = _clean_text(fn, "query", "bndes.R1", query.query, as_input=False)
    page = cast("object", query.page)
    if page is None:
        return text, 1
    if isinstance(page, bool) or not isinstance(page, int) or page < 1 or page > _MAX_PAGE:
        raise bad_argument(fn, "page", "bndes.R1", f"page must be an integer from 1 to {_MAX_PAGE}")
    return text, page


def _envelope(fn: str, body: str) -> dict[str, object]:
    data = object_of(fn, json_of(body))
    if field_of(fn, data, "success") is not True:
        raise mismatch(fn)
    return object_of(fn, field_of(fn, data, "result"))


def _opt_str(fn: str, raw: dict[str, object], key: str, *, blank_none: bool = False) -> str | None:
    value = field_of(fn, raw, key)
    if value is None:
        return None
    if not isinstance(value, str):
        raise mismatch(fn)
    return None if blank_none and value == "" else value


def _whole(fn: str, value: object) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < 0 or value > _MAX_WHOLE:
        raise mismatch(fn)
    return value


def _opt_whole(fn: str, raw: dict[str, object], key: str) -> int | None:
    value = field_of(fn, raw, key)
    return None if value is None else _whole(fn, value)


def _org_title(fn: str, raw: dict[str, object]) -> str | None:
    org = field_of(fn, raw, "organization")
    if org is None:
        return None
    return text_field(fn, object_of(fn, org), "title")


def _summary_of(fn: str, raw: object) -> BndesDatasetSummary:
    item = object_of(fn, raw)
    return BndesDatasetSummary(
        id=text_field(fn, item, "id"),
        name=text_field(fn, item, "name"),
        title=text_field(fn, item, "title"),
        notes=_opt_str(fn, item, "notes"),
        link=_opt_str(fn, item, "url", blank_none=True),
        organization=_org_title(fn, item),
        modified_at=_opt_str(fn, item, "metadata_modified"),
        resource_count=_whole(fn, field_of(fn, item, "num_resources")),
    )


def _resource_of(fn: str, raw: object) -> BndesDatasetResource:
    item = object_of(fn, raw)
    return BndesDatasetResource(
        id=text_field(fn, item, "id"),
        name=text_field(fn, item, "name"),
        format=text_field(fn, item, "format"),
        resource_link=_opt_str(fn, item, "url", blank_none=True),
        description=_opt_str(fn, item, "description"),
        size=_opt_whole(fn, item, "size"),
        last_modified=_opt_str(fn, item, "last_modified"),
    )


def search_datasets(
    query: BndesDatasetSearchQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> BndesDatasetPage:
    """Search public datasets in the BNDES CKAN v3 catalog (20 per page)."""
    fn = "bndes.searchDatasets"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    text, page = _search_query(fn, query)
    start = (page - 1) * _PAGE_SIZE
    encoded = urllib.parse.quote(text, safe="")
    reply = get(client, f"/api/3/action/package_search?q={encoded}&rows={_PAGE_SIZE}&start={start}")
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(ApiErrorKind.NOT_FOUND, fn, f"{fn}: HTTP 404", rule="C-ERR-2")
    result = _envelope(fn, reply.text)
    count = _whole(fn, field_of(fn, result, "count"))
    rows = items_of(fn, field_of(fn, result, "results"))
    items = [_summary_of(fn, row) for row in rows]
    return BndesDatasetPage(items=items, has_more=start + len(items) < count)


def get_dataset(
    name: str,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> BndesDataset | None:
    """Fetch metadata and resources for a BNDES dataset by slug or UUID, or None on 404."""
    fn = "bndes.getDataset"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    text = _clean_text(fn, "name", "bndes.R2", name, as_input=True)
    encoded = urllib.parse.quote(text, safe="")
    reply = get(client, f"/api/3/action/package_show?id={encoded}")
    if reply.status == NOT_FOUND_STATUS:
        return None
    result = _envelope(fn, reply.text)
    tags = [
        text_field(fn, object_of(fn, t), "name") for t in items_of(fn, field_of(fn, result, "tags"))
    ]
    resources = [_resource_of(fn, r) for r in items_of(fn, field_of(fn, result, "resources"))]
    return BndesDataset(
        id=text_field(fn, result, "id"),
        name=text_field(fn, result, "name"),
        title=text_field(fn, result, "title"),
        notes=_opt_str(fn, result, "notes"),
        link=_opt_str(fn, result, "url", blank_none=True),
        organization=_org_title(fn, result),
        license_title=_opt_str(fn, result, "license_title"),
        modified_at=_opt_str(fn, result, "metadata_modified"),
        tags=tags,
        resources=resources,
    )
