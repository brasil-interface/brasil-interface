"""Reference client for the senado domain (domains/senado/rules.pt-br.md), run against recorded fixtures."""

import datetime as dt
import re
from typing import Any, cast

from network import NOT_FOUND, Http, base_url, get
from norm import RefError

DEFAULT_BASE = "https://legis.senado.leg.br"
MAX_CODE = 2**53 - 1  # senado.R1, DEC-512


def code_of(raw: object) -> int:
    """senado.R1: integer from 1 to 2^53 - 1, else invalid_argument."""
    if type(raw) is not int or raw < 1 or raw > MAX_CODE:
        raise RefError(kind="invalid_argument")
    return raw


def as_obj(value: object) -> dict[str, Any]:
    """Return value as a dict or raise upstream."""
    if not isinstance(value, dict):
        raise RefError(kind="upstream")
    return cast("dict[str, Any]", value)


def req_int(obj: dict[str, Any], key: str) -> int:
    """Return a required integer in 1..2^53-1 (rejecting bools/floats/strings) or raise upstream."""
    v = obj.get(key)
    if type(v) is not int or v < 1 or v > MAX_CODE:
        raise RefError(kind="upstream")
    return v


def req_str(obj: dict[str, Any], key: str) -> str:
    """Return a required string field or raise upstream."""
    v = obj.get(key)
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def opt_str(obj: dict[str, Any], key: str) -> str | None:
    """Return an optional string field (missing or null -> None) or raise upstream."""
    v = obj.get(key)
    if v is None:
        return None
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def opt_date(obj: dict[str, Any], key: str) -> str | None:
    """Return an optional ISO date YYYY-MM-DD (missing or null -> None) or raise upstream."""
    v = obj.get(key)
    if v is None:
        return None
    if not isinstance(v, str) or not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", v):
        raise RefError(kind="upstream")
    try:
        return dt.date.fromisoformat(v).isoformat()
    except ValueError:
        raise RefError(kind="upstream") from None


def senator_of(holder: object) -> dict[str, Any]:
    """senado.R5: map a Parlamentar object to Senator."""
    ip = as_obj(as_obj(holder).get("IdentificacaoParlamentar"))
    return {
        "code": req_str(ip, "CodigoParlamentar"),
        "name": req_str(ip, "NomeParlamentar"),
        "fullName": req_str(ip, "NomeCompletoParlamentar"),
        "gender": req_str(ip, "SexoParlamentar"),
        "party": opt_str(ip, "SiglaPartidoParlamentar"),
        "uf": req_str(ip, "UfParlamentar"),
        "photo": opt_str(ip, "UrlFotoParlamentar"),
        "page": opt_str(ip, "UrlPaginaParlamentar"),
        "email": opt_str(ip, "EmailParlamentar"),
    }


def matter_of(raw: object) -> dict[str, Any]:
    """senado.R7: map a /dadosabertos/processo row object to Matter."""
    m = as_obj(raw)
    tram = req_str(m, "tramitando")
    if tram == "Sim":
        in_progress = True
    elif tram == "Não":
        in_progress = False
    else:
        raise RefError(kind="upstream")
    return {
        "id": req_int(m, "id"),
        "code": req_int(m, "codigoMateria"),
        "identification": req_str(m, "identificacao"),
        "inProgress": in_progress,
        "documentType": opt_str(m, "tipoDocumento"),
        "summary": opt_str(m, "ementa"),
        "author": opt_str(m, "autoria"),
        "presentedOn": opt_date(m, "dataApresentacao"),
        "currentStatus": opt_str(m, "situacaoAtual"),
        "document": opt_str(m, "urlDocumento"),
    }


def _get_matter(http: Http, base: str, raw_code: object) -> dict[str, object]:
    code = code_of(raw_code)
    status, body = get(http, f"{base}/dadosabertos/processo?codigoMateria={code}", also=(NOT_FOUND,))
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    if not isinstance(body, list):
        raise RefError(kind="upstream")
    rows = cast("list[object]", body)
    if not rows:
        return {"returns": None}
    if len(rows) > 1:
        raise RefError(kind="upstream")
    return {"returns": matter_of(rows[0])}


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object] | None:
    """Answer one senado case (options first: C-SIG-12, senado.R10)."""
    del contract
    op = case["fn"].split(".")[1]
    args = case["args"]
    opts: dict[str, Any] = case.get("options") or {}
    base = base_url(opts, DEFAULT_BASE)
    if op == "listSenators":
        status, body = get(http, f"{base}/dadosabertos/senador/lista/atual.json", also=(NOT_FOUND,))
        if status == NOT_FOUND:
            raise RefError(kind="not_found")
        root = as_obj(as_obj(body).get("ListaParlamentarEmExercicio"))
        ps = as_obj(root.get("Parlamentares"))
        items = ps.get("Parlamentar")
        if not isinstance(items, list):
            raise RefError(kind="upstream")
        return {"returns": [senator_of(item) for item in cast("list[object]", items)]}
    if op == "getSenator":
        code = code_of(args[0])
        status, body = get(http, f"{base}/dadosabertos/senador/{code}.json", also=(NOT_FOUND,))
        if status == NOT_FOUND:
            raise RefError(kind="not_found")
        det = as_obj(as_obj(body).get("DetalheParlamentar"))
        parl = det.get("Parlamentar")
        if parl is None:
            return {"returns": None}
        return {"returns": senator_of(parl)}
    if op == "getMatter":
        return _get_matter(http, base, args[0])
    return None
