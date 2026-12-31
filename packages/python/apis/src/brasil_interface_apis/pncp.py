# Copyright 2023-2026 Pietro Bondioli
"""PNCP (Portal Nacional de Contratações Públicas) public API client (pncp.R1 to R9).

Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code was copied.
"""

import datetime as dt
import re
from dataclasses import dataclass
from typing import Final

from brasil_interface_apis._decimal import decimal_of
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
    Refusal,
    client_of,
    get,
    items_of,
    json_of,
    object_of,
    text_field,
)

__all__ = [
    "Organ",
    "Tender",
    "TenderPage",
    "TenderQuery",
    "get_organ",
    "list_tenders",
]

_BASE_URL: Final = "https://pncp.gov.br"
_PAGE_SIZE: Final = 10
_MODALITY_MIN: Final = 1
_MODALITY_MAX: Final = 9999
_WHOLE_MAX: Final = 2**53 - 1
_NO_CONTENT: Final = 204
_ISO_DATE: Final = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")
_CNPJ_SEPS: Final = str.maketrans("", "", "./- ")
_CNPJ_DIGITS: Final = re.compile(r"[0-9A-Za-z]{12}[0-9]{2}")


@dataclass(frozen=True, slots=True)
class TenderQuery:
    """Query parameters for `list_tenders` (pncp.R2)."""

    start_date: str
    end_date: str
    modality: int
    page: int | None = None


@dataclass(frozen=True, slots=True)
class Tender:
    """Public procurement notice summary returned by `list_tenders` (pncp.R4)."""

    control_number: str
    purchase_number: str
    year: int
    process: str | None
    organ_cnpj: str
    organ_name: str
    unit_name: str
    municipality: str
    uf: str
    modality_id: int
    modality_name: str
    status: str
    description: str
    estimated_total: str | None
    published_at: str


@dataclass(frozen=True, slots=True)
class TenderPage:
    """One page of `Tender` notices (pncp.R4)."""

    items: tuple[Tender, ...]
    has_more: bool


@dataclass(frozen=True, slots=True)
class Organ:
    """Public government organ metadata returned by `get_organ` (pncp.R6)."""

    cnpj: str
    legal_name: str
    trade_name: str | None
    legal_nature_code: str | None
    legal_nature: str | None
    sphere: str | None
    power: str | None
    status: str | None
    active: bool
    validated: bool


def _query_date(fn: str, field: str, value: object) -> int:
    if not isinstance(value, str):
        raise bad_argument(fn, field, "pncp.R2", f"{field} must be a string")
    if _ISO_DATE.fullmatch(value) is None:
        raise bad_input(fn, field, "pncp.R2", f"{field} is not an ISO date")
    day = parse_day(value)
    if day is None:
        raise bad_input(fn, field, "pncp.R2", f"{field} is not an ISO date")
    return day


def _query_int(fn: str, field: str, value: object, lo: int, hi: int) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < lo or value > hi:
        raise bad_argument(fn, field, "pncp.R2", f"{field} must be an integer in [{lo}, {hi}]")
    return value


def _query_of(fn: str, query: object) -> tuple[str, str, int, int]:
    if not isinstance(query, TenderQuery):
        raise bad_argument(fn, "query", "pncp.R2", "query must be a TenderQuery")
    start = _query_date(fn, "startDate", query.start_date)
    end = _query_date(fn, "endDate", query.end_date)
    modality = _query_int(fn, "modality", query.modality, _MODALITY_MIN, _MODALITY_MAX)
    page = 1 if query.page is None else _query_int(fn, "page", query.page, 1, _WHOLE_MAX)
    if start > end:
        raise bad_argument(fn, "endDate", "pncp.R2", "endDate must be on or after startDate")
    return (
        dt.date.fromordinal(start).isoformat().replace("-", ""),
        dt.date.fromordinal(end).isoformat().replace("-", ""),
        modality,
        page,
    )


def _cnpj_of(fn: str, value: object) -> str:
    if not isinstance(value, str):
        raise bad_input(fn, "cnpj", "pncp.R5", "cnpj must be a string")
    if not within_cap(value):
        raise bad_argument(fn, "cnpj", "pncp.R5", "cnpj is longer than 256 code points")
    check_text(fn, "cnpj", value)
    digits = trim(value).translate(_CNPJ_SEPS)
    if _CNPJ_DIGITS.fullmatch(digits) is None:
        raise bad_argument(
            fn,
            "cnpj",
            "pncp.R5",
            "cnpj must be 12 alphanumeric characters and 2 digits",
        )
    return digits.upper()


def _mismatch(fn: str) -> BrasilInterfaceApiError:
    return BrasilInterfaceApiError(
        ApiErrorKind.UPSTREAM,
        fn,
        f"{fn}: the reply has an unknown shape",
        rule="C-ERR-2",
    )


def _whole_field(fn: str, record: dict[str, object], key: str) -> int:
    value = record.get(key)
    if isinstance(value, bool) or not isinstance(value, int) or value < 0 or value > _WHOLE_MAX:
        raise _mismatch(fn)
    return value


def _bool_field(fn: str, record: dict[str, object], key: str) -> bool:
    value = record.get(key)
    if not isinstance(value, bool):
        raise _mismatch(fn)
    return value


def _opt_str(fn: str, record: dict[str, object], key: str) -> str | None:
    if key not in record or record[key] is None:
        return None
    value = record[key]
    if not isinstance(value, str):
        raise _mismatch(fn)
    return value


def _opt_decimal(fn: str, record: dict[str, object], key: str) -> str | None:
    if key not in record or record[key] is None:
        return None
    return decimal_of(fn, record, key)


def _tender_of(fn: str, raw: object) -> Tender:
    row = object_of(fn, raw)
    organ = object_of(fn, row.get("orgaoEntidade"))
    unit = object_of(fn, row.get("unidadeOrgao"))
    return Tender(
        control_number=text_field(fn, row, "numeroControlePNCP"),
        purchase_number=text_field(fn, row, "numeroCompra"),
        year=_whole_field(fn, row, "anoCompra"),
        process=_opt_str(fn, row, "processo"),
        organ_cnpj=text_field(fn, organ, "cnpj"),
        organ_name=text_field(fn, organ, "razaoSocial"),
        unit_name=text_field(fn, unit, "nomeUnidade"),
        municipality=text_field(fn, unit, "municipioNome"),
        uf=text_field(fn, unit, "ufSigla"),
        modality_id=_whole_field(fn, row, "modalidadeId"),
        modality_name=text_field(fn, row, "modalidadeNome"),
        status=text_field(fn, row, "situacaoCompraNome"),
        description=text_field(fn, row, "objetoCompra"),
        estimated_total=_opt_decimal(fn, row, "valorTotalEstimado"),
        published_at=text_field(fn, row, "dataPublicacaoPncp"),
    )


def _has_more_of(fn: str, body: dict[str, object]) -> bool:
    if "paginasRestantes" in body and body["paginasRestantes"] is not None:
        return _whole_field(fn, body, "paginasRestantes") > 0
    if "numeroPagina" in body and "totalPaginas" in body:
        return _whole_field(fn, body, "numeroPagina") < _whole_field(fn, body, "totalPaginas")
    raise _mismatch(fn)


def list_tenders(
    query: TenderQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> TenderPage:
    """List one page of public procurement notices published on PNCP."""
    fn = "pncp.listTenders"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    start, end, modality, page = _query_of(fn, query)
    path = (
        "/api/consulta/v1/contratacoes/publicacao"
        f"?dataInicial={start}&dataFinal={end}&codigoModalidadeContratacao={modality}"
        f"&pagina={page}&tamanhoPagina={_PAGE_SIZE}"
    )
    reply = get(client, path)
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(
            ApiErrorKind.NOT_FOUND,
            fn,
            f"{fn}: HTTP 404",
            rule="pncp.R7",
        )
    if reply.status == _NO_CONTENT:
        return TenderPage(items=(), has_more=False)
    body = object_of(fn, json_of(reply.text))
    if "data" not in body:
        raise _mismatch(fn)
    rows = items_of(fn, body["data"])
    return TenderPage(
        items=tuple(_tender_of(fn, row) for row in rows),
        has_more=_has_more_of(fn, body),
    )


def get_organ(
    cnpj: str,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> Organ | None:
    """Look up public metadata for a government organ by CNPJ, or None when not registered."""
    fn = "pncp.getOrgan"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    digits = _cnpj_of(fn, cnpj)
    reply = get(client, f"/api/pncp/v1/orgaos/{digits}", refusal=Refusal("cnpj", "pncp.R5"))
    if reply.status == NOT_FOUND_STATUS:
        return None
    row = object_of(fn, json_of(reply.text))
    return Organ(
        cnpj=text_field(fn, row, "cnpj"),
        legal_name=text_field(fn, row, "razaoSocial"),
        trade_name=_opt_str(fn, row, "nomeFantasia"),
        legal_nature_code=_opt_str(fn, row, "codigoNaturezaJuridica"),
        legal_nature=_opt_str(fn, row, "descricaoNaturezaJuridica"),
        sphere=_opt_str(fn, row, "esferaId"),
        power=_opt_str(fn, row, "poderId"),
        status=_opt_str(fn, row, "situacaoCadastral"),
        active=_bool_field(fn, row, "statusAtivo"),
        validated=_bool_field(fn, row, "validado"),
    )
