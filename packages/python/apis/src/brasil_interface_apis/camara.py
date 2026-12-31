# Copyright 2023-2026 Pietro Bondioli
"""Câmara dos Deputados Dados Abertos API v2 client (camara.R1 to R10)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface_apis._text import check_text, trim, uf_of, within_cap
from brasil_interface_apis.errors import (
    ApiErrorKind,
    BrasilInterfaceApiError,
    bad_argument,
    bad_input,
)
from brasil_interface_apis.http import (
    MAX_SAFE_INTEGER,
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
    "Bill",
    "BillPage",
    "BillSummary",
    "Deputy",
    "DeputySummary",
    "get_bill",
    "get_deputy",
    "list_bills",
    "list_deputies",
]

_BASE_URL: Final = "https://dadosabertos.camara.leg.br"
_BILL_TYPE: Final = re.compile(r"[A-Z]{1,10}")
_MIN_YEAR: Final = 1900
_MAX_YEAR: Final = 2199


@dataclass(frozen=True, slots=True)
class DeputySummary:
    """One federal deputy row from GET /api/v2/deputados (camara.R5)."""

    id: int
    name: str
    party: str
    uf: str
    legislature: int
    photo: str | None
    email: str | None


@dataclass(frozen=True, slots=True)
class Deputy:
    """Public details of one deputy from GET /api/v2/deputados/{deputyId} (camara.R6, DEC-501)."""

    id: int
    name: str
    civil_name: str
    party: str
    uf: str
    legislature: int
    status: str | None
    email: str | None
    photo: str | None
    education: str | None
    birth_uf: str | None
    birth_city: str | None
    website: str | None


@dataclass(frozen=True, slots=True)
class BillSummary:
    """One legislative bill row from GET /api/v2/proposicoes (camara.R7)."""

    id: int
    bill_type: str
    type_code: int
    number: int
    year: int
    summary: str
    presented_at: str | None


@dataclass(frozen=True, slots=True)
class BillPage:
    """One page of legislative bills from GET /api/v2/proposicoes (camara.R7)."""

    items: list[BillSummary]
    has_more: bool


@dataclass(frozen=True, slots=True)
class Bill:
    """Public details of one legislative bill from GET /api/v2/proposicoes/{billId} (camara.R7)."""

    id: int
    bill_type: str
    type_code: int
    number: int
    year: int
    summary: str
    presented_at: str | None
    type_description: str | None
    detailed_summary: str | None
    keywords: str | None
    status: str | None
    status_body: str | None
    full_text: str | None


def _int_arg(fn: str, field: str, value: object, lo: int, hi: int, rule: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or not lo <= value <= hi:
        raise bad_argument(fn, field, rule, f"{field} must be an integer from {lo} to {hi}")
    return value


def _bill_type_of(fn: str, value: object) -> str:
    if not isinstance(value, str):
        raise bad_input(fn, "billType", "camara.R3", "billType must be a string")
    if not within_cap(value):
        raise bad_argument(fn, "billType", "camara.R3", "billType is longer than 256 code points")
    check_text(fn, "billType", value)
    code = trim(value).translate(
        str.maketrans("abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ"),
    )
    if _BILL_TYPE.fullmatch(code) is None:
        raise bad_argument(fn, "billType", "camara.R3", "billType must be 1 to 10 ASCII letters")
    return code


def _int_field(fn: str, raw: dict[str, object], name: str, lo: int = 0) -> int:
    value = field_of(fn, raw, name)
    if isinstance(value, bool) or not isinstance(value, int) or not lo <= value <= MAX_SAFE_INTEGER:
        raise mismatch(fn)
    return value


def _opt_object(fn: str, raw: dict[str, object], name: str) -> dict[str, object] | None:
    value = field_of(fn, raw, name)
    return None if value is None else object_of(fn, value)


def _page_arg(fn: str, value: object) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise bad_input(fn, "page", "camara.R3", "page must be an integer")
    return _int_arg(fn, "page", value, 1, MAX_SAFE_INTEGER, "camara.R3")


def _has_next_link(fn: str, envelope: dict[str, object]) -> bool:
    links = field_of(fn, envelope, "links")
    has_next = False
    for entry in items_of(fn, links):
        if text_field(fn, object_of(fn, entry), "rel") == "next":
            has_next = True
    return has_next


def _dados_of(fn: str, text: str) -> object:
    return field_of(fn, object_of(fn, json_of(text)), "dados")


def _deputy_summary(fn: str, item: object) -> DeputySummary:
    raw = object_of(fn, item)
    return DeputySummary(
        id=_int_field(fn, raw, "id", 1),
        name=text_field(fn, raw, "nome"),
        party=text_field(fn, raw, "siglaPartido"),
        uf=text_field(fn, raw, "siglaUf"),
        legislature=_int_field(fn, raw, "idLegislatura"),
        photo=text_or_null(fn, raw, "urlFoto"),
        email=text_or_null(fn, raw, "email"),
    )


def _deputy_detail(fn: str, item: object) -> Deputy:
    raw = object_of(fn, item)
    status = object_of(fn, field_of(fn, raw, "ultimoStatus"))
    email = text_or_null(fn, status, "email")
    cabinet = _opt_object(fn, status, "gabinete")
    if email is None and cabinet is not None:
        email = text_or_null(fn, cabinet, "email")
    return Deputy(
        id=_int_field(fn, raw, "id", 1),
        name=text_field(fn, status, "nome"),
        civil_name=text_field(fn, raw, "nomeCivil"),
        party=text_field(fn, status, "siglaPartido"),
        uf=text_field(fn, status, "siglaUf"),
        legislature=_int_field(fn, status, "idLegislatura"),
        status=text_or_null(fn, status, "situacao"),
        email=email,
        photo=text_or_null(fn, status, "urlFoto"),
        education=text_or_null(fn, raw, "escolaridade"),
        birth_uf=text_or_null(fn, raw, "ufNascimento"),
        birth_city=text_or_null(fn, raw, "municipioNascimento"),
        website=text_or_null(fn, raw, "urlWebsite"),
    )


def _bill_summary(fn: str, item: object) -> BillSummary:
    raw = object_of(fn, item)
    return BillSummary(
        id=_int_field(fn, raw, "id", 1),
        bill_type=text_field(fn, raw, "siglaTipo"),
        type_code=_int_field(fn, raw, "codTipo"),
        number=_int_field(fn, raw, "numero"),
        year=_int_field(fn, raw, "ano"),
        summary=text_field(fn, raw, "ementa"),
        presented_at=text_or_null(fn, raw, "dataApresentacao"),
    )


def _bill_detail(fn: str, item: object) -> Bill:
    raw = object_of(fn, item)
    base = _bill_summary(fn, raw)
    proc = _opt_object(fn, raw, "statusProposicao")
    return Bill(
        id=base.id,
        bill_type=base.bill_type,
        type_code=base.type_code,
        number=base.number,
        year=base.year,
        summary=base.summary,
        presented_at=base.presented_at,
        type_description=text_or_null(fn, raw, "descricaoTipo"),
        detailed_summary=text_or_null(fn, raw, "ementaDetalhada"),
        keywords=text_or_null(fn, raw, "keywords"),
        status=None if proc is None else text_or_null(fn, proc, "descricaoSituacao"),
        status_body=None if proc is None else text_or_null(fn, proc, "siglaOrgao"),
        full_text=text_or_null(fn, raw, "urlInteiroTeor"),
    )


def list_deputies(
    uf: str,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[DeputySummary]:
    """List federal deputies of one UF (up to 100 per call)."""
    fn = "camara.listDeputies"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    code = uf_of(fn, uf)
    reply = get(client, f"/api/v2/deputados?siglaUf={code}&itens=100&ordem=ASC&ordenarPor=nome")
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(
            ApiErrorKind.NOT_FOUND,
            fn,
            f"{fn}: HTTP 404",
            rule="camara.R8",
        )
    return [_deputy_summary(fn, row) for row in items_of(fn, _dados_of(fn, reply.text))]


def get_deputy(
    deputy_id: int,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> Deputy | None:
    """Public details of one deputy by id, or None on HTTP 404."""
    fn = "camara.getDeputy"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    valid_id = _int_arg(fn, "deputyId", deputy_id, 1, MAX_SAFE_INTEGER, "camara.R2")
    reply = get(client, f"/api/v2/deputados/{valid_id}")
    if reply.status == NOT_FOUND_STATUS:
        return None
    return _deputy_detail(fn, _dados_of(fn, reply.text))


def list_bills(
    bill_type: str,
    year: int,
    page: int = 1,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> BillPage:
    """List one page of legislative bills by type code, year and page (up to 100 per call)."""
    fn = "camara.listBills"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    kind = _bill_type_of(fn, bill_type)
    valid_year = _int_arg(fn, "year", year, _MIN_YEAR, _MAX_YEAR, "camara.R3")
    valid_page = _page_arg(fn, page)
    reply = get(
        client,
        f"/api/v2/proposicoes?siglaTipo={kind}&ano={valid_year}&pagina={valid_page}&itens=100&ordem=ASC&ordenarPor=id",
    )
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(
            ApiErrorKind.NOT_FOUND,
            fn,
            f"{fn}: HTTP 404",
            rule="camara.R8",
        )
    envelope = object_of(fn, json_of(reply.text))
    dados = field_of(fn, envelope, "dados")
    return BillPage(
        items=[_bill_summary(fn, row) for row in items_of(fn, dados)],
        has_more=_has_next_link(fn, envelope),
    )


def get_bill(
    bill_id: int,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> Bill | None:
    """Public details of one legislative bill by id, or None on HTTP 404."""
    fn = "camara.getBill"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    valid_id = _int_arg(fn, "billId", bill_id, 1, MAX_SAFE_INTEGER, "camara.R2")
    reply = get(client, f"/api/v2/proposicoes/{valid_id}")
    if reply.status == NOT_FOUND_STATUS:
        return None
    return _bill_detail(fn, _dados_of(fn, reply.text))
