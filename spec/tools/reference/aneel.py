"""Reference client for aneel.listTariffFlags and aneel.searchDatasets, run against fixtures."""

import datetime as dt
import re
from typing import Any, cast
from urllib.parse import quote

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, decimal_text, is_digits, trim

DEFAULT_BASE = "https://dadosabertos.aneel.gov.br"
RESOURCE_ID = "0591b8f6-fe54-437b-b72b-1aa2efd46e42"
FLAG_PAGE_SIZE = 50
DATASET_PAGE_SIZE = 20
MAX_PAGE = 1_000_000
WHOLE_MAX = 2**53 - 1
ISO_DATE_RE = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")


def page_of(raw: object) -> int:
    """aneel.R1: integer from 1 to 1_000_000."""
    if isinstance(raw, float) and raw.is_integer():  # DEC-336
        raw = int(raw)
    if isinstance(raw, bool) or not isinstance(raw, int) or not (1 <= raw <= MAX_PAGE):
        raise RefError(kind="invalid_argument")
    return raw


def query_text_of(raw: object) -> str:
    """aneel.R4: string <= 256 code points before trim, valid UTF-8, trimmed non-empty."""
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


def present(row: dict[str, Any], key: str) -> object:
    """Return a required field, else upstream."""
    if key not in row:
        raise RefError(kind="upstream")
    return row[key]


def whole_non_neg(row: dict[str, Any], key: str) -> int:
    """Return a required whole JSON number in [0, 2^53 - 1] (144.0 is 144), else upstream."""
    text = decimal_text(present(row, key))
    if not is_digits(text) or len(text) > len(str(WHOLE_MAX)) or int(text) > WHOLE_MAX:
        raise RefError(kind="upstream")
    return int(text)


def req_str(row: dict[str, Any], key: str) -> str:
    """Return a required string field, else upstream."""
    if key not in row or not isinstance(row[key], str):
        raise RefError(kind="upstream")
    return cast("str", row[key])


def opt_str(row: dict[str, Any], key: str) -> str | None:
    """Return a present string-or-null field; missing or wrong type raises upstream."""
    if key not in row:
        raise RefError(kind="upstream")
    val = row[key]
    if val is None:
        return None
    if not isinstance(val, str):
        raise RefError(kind="upstream")
    return val


def iso_date(row: dict[str, Any], key: str) -> str:
    """Return a required YYYY-MM-DD ISO date field, else upstream."""
    text = req_str(row, key)
    if not ISO_DATE_RE.fullmatch(text):
        raise RefError(kind="upstream")
    try:
        return dt.date.fromisoformat(text).isoformat()
    except ValueError:
        raise RefError(kind="upstream") from None


def envelope(body: object) -> dict[str, Any]:
    """aneel.R3/R6: CKAN v3 response must have success === true and object result."""
    if not isinstance(body, dict):
        raise RefError(kind="upstream")
    data = cast("dict[str, Any]", body)
    if data.get("success") is not True or not isinstance(data.get("result"), dict):
        raise RefError(kind="upstream")
    return cast("dict[str, Any]", data["result"])


def tariff_flag(item: object) -> dict[str, Any]:
    """Map one datastore_search record to TariffFlag (aneel.R3)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "id": whole_non_neg(row, "_id"),
        "generatedDate": iso_date(row, "DatGeracaoConjuntoDados"),
        "competenceDate": iso_date(row, "DatCompetencia"),
        "flagName": req_str(row, "NomBandeiraAcionada"),
        "additionalValue": req_str(row, "VlrAdicionalBandeira"),
    }


def dataset_summary(item: object) -> dict[str, Any]:
    """Map one package_search result to AneelDatasetSummary (aneel.R6)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    if "organization" not in row:
        raise RefError(kind="upstream")
    org = row["organization"]
    if org is None:
        org_title: str | None = None
    elif isinstance(org, dict):
        org_title = opt_str(cast("dict[str, Any]", org), "title")
    else:
        raise RefError(kind="upstream")
    return {
        "id": req_str(row, "id"),
        "name": req_str(row, "name"),
        "title": req_str(row, "title"),
        "notes": opt_str(row, "notes"),
        "organization": org_title,
        "resourceCount": whole_non_neg(row, "num_resources"),
        "modifiedAt": opt_str(row, "metadata_modified"),
        "licenseTitle": opt_str(row, "license_title"),
    }


def answer_flags(opts: dict[str, Any], args: list[Any], http: Http) -> dict[str, object]:
    """Answer aneel.listTariffFlags (aneel.R1-R3, R7-R9)."""
    base = base_url(opts, DEFAULT_BASE)
    page = page_of(args[0])
    offset = (page - 1) * FLAG_PAGE_SIZE
    url = f"{base}/api/3/action/datastore_search?resource_id={RESOURCE_ID}&limit={FLAG_PAGE_SIZE}&offset={offset}"
    status, body = get(http, url, also=(NOT_FOUND,))
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    result = envelope(body)
    total = whole_non_neg(result, "total")
    records = result.get("records")
    if not isinstance(records, list):
        raise RefError(kind="upstream")
    items = [tariff_flag(r) for r in cast("list[object]", records)]
    return {"returns": {"items": items, "hasMore": offset + len(items) < total}}


def answer_datasets(opts: dict[str, Any], args: list[Any], http: Http) -> dict[str, object]:
    """Answer aneel.searchDatasets (aneel.R1, R4-R9)."""
    base = base_url(opts, DEFAULT_BASE)
    raw_query = args[0]
    if not isinstance(raw_query, dict):
        raise RefError(kind="invalid_argument")
    qobj = cast("dict[str, Any]", raw_query)
    if set(qobj) - {"query", "page"}:
        raise RefError(kind="invalid_argument")
    text = query_text_of(qobj.get("query"))
    raw_page = qobj.get("page")
    page = 1 if raw_page is None else page_of(raw_page)
    start = (page - 1) * DATASET_PAGE_SIZE
    url = f"{base}/api/3/action/package_search?q={quote(text, safe='')}&rows={DATASET_PAGE_SIZE}&start={start}"
    status, body = get(http, url, also=(NOT_FOUND,))
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    result = envelope(body)
    count = whole_non_neg(result, "count")
    results = result.get("results")
    if not isinstance(results, list):
        raise RefError(kind="upstream")
    items = [dataset_summary(r) for r in cast("list[object]", results)]
    return {"returns": {"items": items, "hasMore": start + len(items) < count}}


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object]:
    """Dispatch aneel reference cases."""
    del contract
    opts: dict[str, Any] = case.get("options") or {}
    if case["fn"] == "aneel.listTariffFlags":
        return answer_flags(opts, case["args"], http)
    return answer_datasets(opts, case["args"], http)
