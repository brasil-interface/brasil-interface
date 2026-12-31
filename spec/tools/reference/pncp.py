"""Reference client for pncp.* (domains/pncp/rules.pt-br.md), run against recorded fixtures."""

import datetime as dt
import re
from typing import Any, cast

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, decimal_text, trim

DEFAULT_BASE = "https://pncp.gov.br"
PAGE_SIZE = 10
MODALITY_MIN, MODALITY_MAX = 1, 9999
WHOLE_MAX = 2**53 - 1
QUERY_FIELDS = frozenset(["startDate", "endDate", "modality", "page"])
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
CNPJ_RE = re.compile(r"[0-9A-Za-z]{12}[0-9]{2}")
CNPJ_SEPS = str.maketrans("", "", "./- ")
BAD_REQUEST = 400
NO_CONTENT = 204


def _iso_date(raw: object) -> dt.date:
    if not isinstance(raw, str):
        raise RefError(kind="invalid_argument")
    if not DATE_RE.fullmatch(raw):
        raise RefError(kind="invalid_input")
    try:
        return dt.date.fromisoformat(raw)
    except ValueError:
        raise RefError(kind="invalid_input") from None


def _whole(raw: object, lo: int, hi: int, kind: str) -> int:
    if isinstance(raw, bool) or not isinstance(raw, int):
        raise RefError(kind=kind)
    if raw < lo or raw > hi:
        raise RefError(kind=kind)
    return raw


def _cnpj(raw: object) -> str:
    if not isinstance(raw, str):
        raise RefError(kind="invalid_input")
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_input") from None
    digits = trim(raw).translate(CNPJ_SEPS)
    if CNPJ_RE.fullmatch(digits) is None:
        raise RefError(kind="invalid_argument")
    return digits.upper()


def _req_str(row: dict[str, Any], key: str) -> str:
    val = row.get(key)
    if key not in row or not isinstance(val, str):
        raise RefError(kind="upstream")
    return val


def _opt_str(row: dict[str, Any], key: str) -> str | None:
    if key not in row or row[key] is None:
        return None
    if not isinstance(row[key], str):
        raise RefError(kind="upstream")
    return row[key]


def _req_int(row: dict[str, Any], key: str) -> int:
    if key not in row:
        raise RefError(kind="upstream")
    return _whole(row[key], 0, WHOLE_MAX, "upstream")


def _req_bool(row: dict[str, Any], key: str) -> bool:
    if key not in row or not isinstance(row[key], bool):
        raise RefError(kind="upstream")
    return row[key]


def _req_obj(row: dict[str, Any], key: str) -> dict[str, Any]:
    val = row.get(key)
    if key not in row or not isinstance(val, dict):
        raise RefError(kind="upstream")
    return cast("dict[str, Any]", val)


def _opt_decimal(row: dict[str, Any], key: str) -> str | None:
    if key not in row or row[key] is None:
        return None
    return decimal_text(row[key])


def _query(raw: object) -> tuple[dt.date, dt.date, int, int]:
    if not isinstance(raw, dict):
        raise RefError(kind="invalid_argument")
    q = cast("dict[str, Any]", raw)
    for key in q:
        if key not in QUERY_FIELDS:
            raise RefError(kind="invalid_argument")
    start = _iso_date(q.get("startDate"))
    end = _iso_date(q.get("endDate"))
    modality = _whole(q.get("modality"), MODALITY_MIN, MODALITY_MAX, "invalid_argument")
    page_raw = q.get("page")
    page = 1 if page_raw is None else _whole(page_raw, 1, WHOLE_MAX, "invalid_argument")
    if start > end:
        raise RefError(kind="invalid_argument")
    return start, end, modality, page


def _tender(raw: object) -> dict[str, Any]:
    if not isinstance(raw, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", raw)
    organ = _req_obj(row, "orgaoEntidade")
    unit = _req_obj(row, "unidadeOrgao")
    return {
        "controlNumber": _req_str(row, "numeroControlePNCP"),
        "purchaseNumber": _req_str(row, "numeroCompra"),
        "year": _req_int(row, "anoCompra"),
        "process": _opt_str(row, "processo"),
        "organCnpj": _req_str(organ, "cnpj"),
        "organName": _req_str(organ, "razaoSocial"),
        "unitName": _req_str(unit, "nomeUnidade"),
        "municipality": _req_str(unit, "municipioNome"),
        "uf": _req_str(unit, "ufSigla"),
        "modalityId": _req_int(row, "modalidadeId"),
        "modalityName": _req_str(row, "modalidadeNome"),
        "status": _req_str(row, "situacaoCompraNome"),
        "description": _req_str(row, "objetoCompra"),
        "estimatedTotal": _opt_decimal(row, "valorTotalEstimado"),
        "publishedAt": _req_str(row, "dataPublicacaoPncp"),
    }


def _has_more(body: dict[str, Any]) -> bool:
    if "paginasRestantes" in body and body["paginasRestantes"] is not None:
        return _whole(body["paginasRestantes"], 0, WHOLE_MAX, "upstream") > 0
    if "numeroPagina" in body and "totalPaginas" in body:
        return _whole(body["numeroPagina"], 0, WHOLE_MAX, "upstream") < _whole(
            body["totalPaginas"], 0, WHOLE_MAX, "upstream"
        )
    raise RefError(kind="upstream")


def _list_tenders(args: list[Any], opts: dict[str, Any], http: Http) -> dict[str, Any]:
    base = base_url(opts, DEFAULT_BASE)
    start, end, modality, page = _query(args[0])
    url = (
        f"{base}/api/consulta/v1/contratacoes/publicacao"
        f"?dataInicial={start.strftime('%Y%m%d')}&dataFinal={end.strftime('%Y%m%d')}"
        f"&codigoModalidadeContratacao={modality}&pagina={page}&tamanhoPagina={PAGE_SIZE}"
    )
    status, body = get(http, url)
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    if status == NO_CONTENT:
        return {"items": [], "hasMore": False}
    if not isinstance(body, dict) or "data" not in body or not isinstance(body["data"], list):
        raise RefError(kind="upstream")
    items = [_tender(item) for item in body["data"]]
    return {"items": items, "hasMore": _has_more(cast("dict[str, Any]", body))}


def _get_organ(args: list[Any], opts: dict[str, Any], http: Http) -> dict[str, Any] | None:
    base = base_url(opts, DEFAULT_BASE)
    cnpj = _cnpj(args[0])
    status, body = get(http, f"{base}/api/pncp/v1/orgaos/{cnpj}", also=(BAD_REQUEST,))
    if status == NOT_FOUND:
        return None
    if status == BAD_REQUEST:
        raise RefError(kind="invalid_input")
    if not isinstance(body, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", body)
    return {
        "cnpj": _req_str(row, "cnpj"),
        "legalName": _req_str(row, "razaoSocial"),
        "tradeName": _opt_str(row, "nomeFantasia"),
        "legalNatureCode": _opt_str(row, "codigoNaturezaJuridica"),
        "legalNature": _opt_str(row, "descricaoNaturezaJuridica"),
        "sphere": _opt_str(row, "esferaId"),
        "power": _opt_str(row, "poderId"),
        "status": _opt_str(row, "situacaoCadastral"),
        "active": _req_bool(row, "statusAtivo"),
        "validated": _req_bool(row, "validado"),
    }


def answer(_contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object] | None:
    """Dispatch one pncp.* call against a replay Http."""
    opts: dict[str, Any] = case.get("options") or {}
    match case["fn"]:
        case "pncp.listTenders":
            return {"returns": _list_tenders(case["args"], opts, http)}
        case "pncp.getOrgan":
            return {"returns": _get_organ(case["args"], opts, http)}
        case _:
            return None
