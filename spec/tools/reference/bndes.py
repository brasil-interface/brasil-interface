"""Reference client for the bndes domain (domains/bndes/rules.pt-br.md), run against recorded fixtures."""

from typing import Any, cast
from urllib.parse import quote

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, trim

DEFAULT_BASE = "https://dadosabertos.bndes.gov.br"
PAGE_SIZE = 20
WHOLE_MAX = 2**53 - 1
MAX_PAGE = WHOLE_MAX // PAGE_SIZE


def _clean_text(raw: object, *, not_text_kind: str) -> str:
    """Validate text: length cap before UTF-8 check (DEC-345), trim (C-NORM-2), non-empty."""
    if not isinstance(raw, str):
        raise RefError(kind=not_text_kind)
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind=not_text_kind) from None
    text = trim(raw)
    if text == "":
        raise RefError(kind="invalid_argument")
    return text


def _search_query(raw: object) -> tuple[str, int]:
    """bndes.R1: BndesDatasetSearchQuery { query, page? }."""
    if not isinstance(raw, dict):
        raise RefError(kind="invalid_argument")
    obj = cast("dict[str, Any]", raw)
    for k in obj:
        if k not in ("query", "page"):
            raise RefError(kind="invalid_argument")
    text = _clean_text(obj.get("query"), not_text_kind="invalid_argument")
    page_raw = obj.get("page")
    if page_raw is None:
        return text, 1
    if isinstance(page_raw, bool) or not isinstance(page_raw, int) or page_raw < 1 or page_raw > MAX_PAGE:
        raise RefError(kind="invalid_argument")
    return text, page_raw


def _envelope(body: object) -> dict[str, Any]:
    """CKAN v3 envelope: object with `success: true` and object `result`."""
    if not isinstance(body, dict):
        raise RefError(kind="upstream")
    obj = cast("dict[str, Any]", body)
    if obj.get("success") is not True or not isinstance(obj.get("result"), dict):
        raise RefError(kind="upstream")
    return cast("dict[str, Any]", obj["result"])


def _req_str(obj: dict[str, Any], key: str) -> str:
    v = obj.get(key)
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def _opt_str(obj: dict[str, Any], key: str, *, blank_none: bool = False) -> str | None:
    if key not in obj:
        raise RefError(kind="upstream")
    v = obj[key]
    if v is None:
        return None
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    if blank_none and v == "":
        return None
    return v


def _whole(v: object) -> int:
    if isinstance(v, bool) or not isinstance(v, int) or v < 0 or v > WHOLE_MAX:
        raise RefError(kind="upstream")
    return v


def _opt_whole(obj: dict[str, Any], key: str) -> int | None:
    if key not in obj:
        raise RefError(kind="upstream")
    v = obj[key]
    return None if v is None else _whole(v)


def _org_title(obj: dict[str, Any]) -> str | None:
    if "organization" not in obj:
        raise RefError(kind="upstream")
    org = obj["organization"]
    if org is None:
        return None
    if not isinstance(org, dict):
        raise RefError(kind="upstream")
    return _req_str(cast("dict[str, Any]", org), "title")


def _summary(raw: object) -> dict[str, Any]:
    if not isinstance(raw, dict):
        raise RefError(kind="upstream")
    item = cast("dict[str, Any]", raw)
    return {
        "id": _req_str(item, "id"),
        "name": _req_str(item, "name"),
        "title": _req_str(item, "title"),
        "notes": _opt_str(item, "notes"),
        "link": _opt_str(item, "url", blank_none=True),
        "organization": _org_title(item),
        "modifiedAt": _opt_str(item, "metadata_modified"),
        "resourceCount": _whole(item.get("num_resources")),
    }


def _resource(raw: object) -> dict[str, Any]:
    if not isinstance(raw, dict):
        raise RefError(kind="upstream")
    item = cast("dict[str, Any]", raw)
    return {
        "id": _req_str(item, "id"),
        "name": _req_str(item, "name"),
        "format": _req_str(item, "format"),
        "resourceLink": _opt_str(item, "url", blank_none=True),
        "description": _opt_str(item, "description"),
        "size": _opt_whole(item, "size"),
        "lastModified": _opt_str(item, "last_modified"),
    }


def _dataset(result: dict[str, Any]) -> dict[str, Any]:
    tags_raw = result.get("tags")
    resources_raw = result.get("resources")
    if not isinstance(tags_raw, list) or not isinstance(resources_raw, list):
        raise RefError(kind="upstream")
    tags: list[str] = []
    for t in cast("list[object]", tags_raw):
        if not isinstance(t, dict):
            raise RefError(kind="upstream")
        tags.append(_req_str(cast("dict[str, Any]", t), "name"))
    return {
        "id": _req_str(result, "id"),
        "name": _req_str(result, "name"),
        "title": _req_str(result, "title"),
        "notes": _opt_str(result, "notes"),
        "link": _opt_str(result, "url", blank_none=True),
        "organization": _org_title(result),
        "licenseTitle": _opt_str(result, "license_title"),
        "modifiedAt": _opt_str(result, "metadata_modified"),
        "tags": tags,
        "resources": [_resource(r) for r in cast("list[object]", resources_raw)],
    }


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object] | None:
    """Answer one bndes case (options first: C-SIG-12)."""
    del contract
    op = case["fn"].split(".")[1]
    opts: dict[str, Any] = case.get("options") or {}
    base = base_url(opts, DEFAULT_BASE)
    if op == "searchDatasets":
        text, page = _search_query(case["args"][0])
        start = (page - 1) * PAGE_SIZE
        url = f"{base}/api/3/action/package_search?q={quote(text, safe='')}&rows={PAGE_SIZE}&start={start}"
        status, body = get(http, url)
        if status == NOT_FOUND:
            raise RefError(kind="not_found")
        result = _envelope(body)
        count = _whole(result.get("count"))
        rows = result.get("results")
        if not isinstance(rows, list):
            raise RefError(kind="upstream")
        items = [_summary(r) for r in cast("list[object]", rows)]
        return {"returns": {"items": items, "hasMore": start + len(items) < count}}
    if op == "getDataset":
        name = _clean_text(case["args"][0], not_text_kind="invalid_input")
        url = f"{base}/api/3/action/package_show?id={quote(name, safe='')}"
        status, body = get(http, url)
        if status == NOT_FOUND:
            return {"returns": None}
        return {"returns": _dataset(_envelope(body))}
    return None
