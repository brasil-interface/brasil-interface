"""Reference client for the camara domain (domains/camara/rules.pt-br.md), run against recorded fixtures."""

import re
from collections.abc import Callable
from decimal import Decimal
from typing import Any, cast

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, JSON, RefError, trim
from norm import uf as norm_uf

BASE = "https://dadosabertos.camara.leg.br"
MAX_ID = 2**53 - 1
MIN_YEAR = 1900
MAX_YEAR = 2199
BILL_TYPE_RE = re.compile(r"^[A-Z]{1,10}$")


def whole(raw: object, *, lo: int, hi: int, err_kind: str) -> int:
    """Return an integer inside [lo, hi], excluding bool, else raise RefError(err_kind)."""
    if not isinstance(raw, int) or isinstance(raw, bool) or not lo <= raw <= hi:
        raise RefError(kind=err_kind)
    return raw


def bill_type_of(raw: object) -> str:
    """camara.R3: text (C-NORM-1), cap 256 (C-NORM-8), trimmed, ASCII upper, matching ^[A-Z]{1,10}$."""
    if not isinstance(raw, str):
        raise RefError(kind="invalid_input")
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_input") from None
    text = trim(raw).translate(str.maketrans("abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ"))
    if not BILL_TYPE_RE.fullmatch(text):
        raise RefError(kind="invalid_argument")
    return text


def req_str(row: dict[str, Any], key: str) -> str:
    """Return a required string field, or raise upstream."""
    if key not in row or not isinstance(row[key], str):
        raise RefError(kind="upstream")
    return row[key]


def opt_str(row: dict[str, Any], key: str) -> str | None:
    """Return a nullable string field (key must be present), or raise upstream."""
    if key not in row:
        raise RefError(kind="upstream")
    val = row[key]
    if val is None:
        return None
    if not isinstance(val, str):
        raise RefError(kind="upstream")
    return val


def req_int(row: dict[str, Any], key: str, *, lo: int = 0) -> int:
    """Return a required integer field in [lo, 2^53 - 1], or raise upstream."""
    if key not in row:
        raise RefError(kind="upstream")
    raw = row[key]
    if isinstance(raw, Decimal) and re.fullmatch(r"[0-9]+\.0+", str(raw)):  # 144.0 is 144 (DEC-585)
        raw = int(raw)
    return whole(raw, lo=lo, hi=MAX_ID, err_kind="upstream")


def req_obj(row: dict[str, Any], key: str) -> dict[str, Any]:
    """Return a required JSON object field, or raise upstream."""
    if key not in row or not isinstance(row[key], dict):
        raise RefError(kind="upstream")
    return cast("dict[str, Any]", row[key])


def opt_obj(row: dict[str, Any], key: str) -> dict[str, Any] | None:
    """Return a nullable JSON object field (key must be present), or raise upstream."""
    if key not in row:
        raise RefError(kind="upstream")
    val = row[key]
    if val is None:
        return None
    if not isinstance(val, dict):
        raise RefError(kind="upstream")
    return cast("dict[str, Any]", val)


def dados_of(body: JSON) -> object:
    """Return body['dados'] from a JSON object reply, else raise upstream."""
    if not isinstance(body, dict) or "dados" not in body:
        raise RefError(kind="upstream")
    return body["dados"]


def deputy_summary(item: object) -> dict[str, Any]:
    """camara.R5: map one item from GET /api/v2/deputados."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "id": req_int(row, "id", lo=1),
        "name": req_str(row, "nome"),
        "party": req_str(row, "siglaPartido"),
        "uf": req_str(row, "siglaUf"),
        "legislature": req_int(row, "idLegislatura"),
        "photo": opt_str(row, "urlFoto"),
        "email": opt_str(row, "email"),
    }


def deputy_detail(item: object) -> dict[str, Any]:
    """camara.R6: map dados from GET /api/v2/deputados/{id} (omits cpf and dataNascimento)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    status = req_obj(row, "ultimoStatus")
    email = opt_str(status, "email")
    cabinet = opt_obj(status, "gabinete")
    if email is None and cabinet is not None:
        email = opt_str(cabinet, "email")
    return {
        "id": req_int(row, "id", lo=1),
        "name": req_str(status, "nome"),
        "civilName": req_str(row, "nomeCivil"),
        "party": req_str(status, "siglaPartido"),
        "uf": req_str(status, "siglaUf"),
        "legislature": req_int(status, "idLegislatura"),
        "status": opt_str(status, "situacao"),
        "email": email,
        "photo": opt_str(status, "urlFoto"),
        "education": opt_str(row, "escolaridade"),
        "birthUf": opt_str(row, "ufNascimento"),
        "birthCity": opt_str(row, "municipioNascimento"),
        "website": opt_str(row, "urlWebsite"),
    }


def bill_summary(item: object) -> dict[str, Any]:
    """camara.R7: map one item from GET /api/v2/proposicoes."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "id": req_int(row, "id", lo=1),
        "billType": req_str(row, "siglaTipo"),
        "typeCode": req_int(row, "codTipo"),
        "number": req_int(row, "numero"),
        "year": req_int(row, "ano"),
        "summary": req_str(row, "ementa"),
        "presentedAt": opt_str(row, "dataApresentacao"),
    }


def bill_detail(item: object) -> dict[str, Any]:
    """camara.R7: map dados from GET /api/v2/proposicoes/{id}."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    base = bill_summary(row)
    proc = opt_obj(row, "statusProposicao")
    return {
        **base,
        "typeDescription": opt_str(row, "descricaoTipo"),
        "detailedSummary": opt_str(row, "ementaDetalhada"),
        "keywords": opt_str(row, "keywords"),
        "status": opt_str(proc, "descricaoSituacao") if proc is not None else None,
        "statusBody": opt_str(proc, "siglaOrgao") if proc is not None else None,
        "fullText": opt_str(row, "urlInteiroTeor"),
    }


def has_next_link(body: JSON) -> bool:
    """camara.R7: return True if body['links'] has rel == 'next'; raise upstream on bad shape."""
    if not isinstance(body, dict) or "links" not in body or not isinstance(body["links"], list):
        raise RefError(kind="upstream")
    has_next = False
    for entry in cast("list[object]", body["links"]):
        if not isinstance(entry, dict):
            raise RefError(kind="upstream")
        rel = cast("dict[str, Any]", entry).get("rel")
        if not isinstance(rel, str):
            raise RefError(kind="upstream")
        if rel == "next":
            has_next = True
    return has_next


def bill_page_of(http: Http, url: str) -> dict[str, Any]:
    """Fetch a paged bills endpoint: returns {items, hasMore}; 404 raises not_found, bad shape raises upstream."""
    status, body = get(http, url)
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    rows = dados_of(body)
    if not isinstance(rows, list):
        raise RefError(kind="upstream")
    return {
        "items": [bill_summary(r) for r in cast("list[object]", rows)],
        "hasMore": has_next_link(body),
    }


def list_of(http: Http, url: str, mapper: Callable[[object], dict[str, Any]]) -> list[dict[str, Any]]:
    """Fetch a list endpoint: 404 raises not_found, non-list dados raises upstream."""
    status, body = get(http, url)
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    rows = dados_of(body)
    if not isinstance(rows, list):
        raise RefError(kind="upstream")
    return [mapper(r) for r in cast("list[object]", rows)]


def one_of(http: Http, url: str, mapper: Callable[[object], dict[str, Any]]) -> dict[str, Any] | None:
    """Fetch a detail endpoint: 404 returns None, malformed body raises upstream."""
    status, body = get(http, url)
    if status == NOT_FOUND:
        return None
    return mapper(dados_of(body))


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object] | None:
    """Answer one camara case (options first, then parameters in order: camara.R10)."""
    del contract
    op = case["fn"].split(".")[1]
    args = case["args"]
    base = base_url(case.get("options") or {}, BASE)
    if op == "listDeputies":
        uf = norm_uf(args[0])
        return {
            "returns": list_of(
                http, f"{base}/api/v2/deputados?siglaUf={uf}&itens=100&ordem=ASC&ordenarPor=nome", deputy_summary
            )
        }
    if op == "getDeputy":
        return {
            "returns": one_of(
                http,
                f"{base}/api/v2/deputados/{whole(args[0], lo=1, hi=MAX_ID, err_kind='invalid_argument')}",
                deputy_detail,
            )
        }
    if op == "listBills":
        btype = bill_type_of(args[0])
        year = whole(args[1], lo=MIN_YEAR, hi=MAX_YEAR, err_kind="invalid_argument")
        raw_page = args[2]
        if not isinstance(raw_page, int) or isinstance(raw_page, bool):
            raise RefError(kind="invalid_input")
        page = whole(raw_page, lo=1, hi=MAX_ID, err_kind="invalid_argument")
        return {
            "returns": bill_page_of(
                http,
                f"{base}/api/v2/proposicoes?siglaTipo={btype}&ano={year}&pagina={page}&itens=100&ordem=ASC&ordenarPor=id",
            )
        }
    if op == "getBill":
        return {
            "returns": one_of(
                http,
                f"{base}/api/v2/proposicoes/{whole(args[0], lo=1, hi=MAX_ID, err_kind='invalid_argument')}",
                bill_detail,
            )
        }
    return None
