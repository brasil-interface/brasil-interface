# Copyright 2023-2026 Pietro Bondioli
"""TCU Open Data: public rulings and debarred legal entities (tcu.R1 to R9)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface_apis._isodate import parse_day
from brasil_interface_apis._post import post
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
    get,
    items_of,
    json_of,
    mismatch,
    object_of,
    text_field,
    text_or_null,
)

__all__ = [
    "DebarredCompany",
    "Ruling",
    "list_debarred_companies",
    "list_rulings",
]

_RULINGS_BASE: Final = "https://dados-abertos.apps.tcu.gov.br"
_RULINGS_PATH: Final = "/api/acordao/recupera-acordaos"
_DEBARRED_BASE: Final = "https://certidoes.apps.tcu.gov.br"
_DEBARRED_PATH: Final = "/api/publico/responsaveis-inidoneos"
_MAX_LIMIT: Final = 100
_BR_DATE: Final = re.compile(r"([0-9]{2})/([0-9]{2})/([0-9]{4})")


@dataclass(frozen=True, slots=True)
class Ruling:
    """One public TCU ruling (acórdão)."""

    key: str
    type: str
    year: str
    title: str
    number: str
    minutes_number: str | None
    panel: str
    session_date: str
    rapporteur: str
    status: str
    summary: str | None
    file: str | None
    pdf: str | None
    link: str | None


@dataclass(frozen=True, slots=True)
class DebarredCompany:
    """One debarred legal entity (CNPJ) sanctioned by TCU."""

    case_number: str
    name: str
    cnpj: str | None
    municipality: str | None
    state: str | None
    ruling_number: str
    ruling_date: str
    final_judgment_date: str
    sanction_end_date: str
    deliberations: str
    tracking: str


def _br_date_of(fn: str, raw: dict[str, object], name: str) -> str:
    """Parse DD/MM/YYYY into ISO YYYY-MM-DD, or raise upstream (C-SIG-10)."""
    match = _BR_DATE.fullmatch(text_field(fn, raw, name))
    if match is None:
        raise mismatch(fn)
    day, month, year = match.groups()
    iso = f"{year}-{month}-{day}"
    if parse_day(iso) is None:
        raise mismatch(fn)
    return iso


def _check_int(fn: str, field: str, rule: str, value: object, lo: int, hi: int) -> int:
    """Validate an integer parameter (tcu.R1, tcu.R2)."""
    if type(value) is not int:
        raise bad_input(fn, field, rule, f"{field} must be an integer")
    if value < lo or value > hi:
        raise bad_argument(fn, field, rule, f"{field} must be between {lo} and {hi}")
    return value


def _ruling_of(fn: str, item: object) -> Ruling:
    """Parse one ruling object (tcu.R3)."""
    raw = object_of(fn, item)
    return Ruling(
        key=text_field(fn, raw, "key"),
        type=text_field(fn, raw, "tipo"),
        year=text_field(fn, raw, "anoAcordao"),
        title=text_field(fn, raw, "titulo"),
        number=text_field(fn, raw, "numeroAcordao"),
        minutes_number=text_or_null(fn, raw, "numeroAta"),
        panel=text_field(fn, raw, "colegiado"),
        session_date=_br_date_of(fn, raw, "dataSessao"),
        rapporteur=text_field(fn, raw, "relator"),
        status=text_field(fn, raw, "situacao"),
        summary=text_or_null(fn, raw, "sumario"),
        file=text_or_null(fn, raw, "urlArquivo"),
        pdf=text_or_null(fn, raw, "urlArquivoPdf"),
        link=text_or_null(fn, raw, "urlAcordao"),
    )


def _debarred_of(fn: str, item: object) -> DebarredCompany | None:
    """Parse one CNPJ debarred row, or return None to skip non-CNPJ rows (tcu.R7)."""
    raw = object_of(fn, item)
    if text_field(fn, raw, "tipoRegistro") != "CNPJ":
        return None
    return DebarredCompany(
        case_number=text_field(fn, raw, "numeroProcessoFormatado"),
        name=text_field(fn, raw, "nome"),
        cnpj=text_or_null(fn, raw, "numeroRegistro"),
        municipality=text_or_null(fn, raw, "municipio"),
        state=text_or_null(fn, raw, "uf"),
        ruling_number=text_field(fn, raw, "numeroAcordaoFormatado"),
        ruling_date=_br_date_of(fn, raw, "dataAcordao"),
        final_judgment_date=_br_date_of(fn, raw, "dataTransitoEmJulgado"),
        sanction_end_date=_br_date_of(fn, raw, "dataFinalSancao"),
        deliberations=text_field(fn, raw, "linkDeliberacoesProcesso"),
        tracking=text_field(fn, raw, "linkAcompanhamentoProcesso"),
    )


def list_rulings(
    offset: int,
    limit: int,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[Ruling]:
    """List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9)."""
    fn = "tcu.listRulings"
    client = client_of(fn, _RULINGS_BASE, base_url, timeout, user_agent)
    start = _check_int(fn, "offset", "tcu.R1", offset, 0, MAX_SAFE_INTEGER)
    count = _check_int(fn, "limit", "tcu.R2", limit, 1, _MAX_LIMIT)
    reply = get(client, f"{_RULINGS_PATH}?inicio={start}&quantidade={count}")
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(ApiErrorKind.NOT_FOUND, fn, f"{fn}: HTTP 404", rule="tcu.R5")
    return [_ruling_of(fn, item) for item in items_of(fn, json_of(reply.text))]


def list_debarred_companies(
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[DebarredCompany]:
    """List debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8)."""
    fn = "tcu.listDebarredCompanies"
    client = client_of(fn, _DEBARRED_BASE, base_url, timeout, user_agent)
    reply = post(client, _DEBARRED_PATH, "{}")
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(ApiErrorKind.NOT_FOUND, fn, f"{fn}: HTTP 404", rule="tcu.R8")
    out: list[DebarredCompany] = []
    for item in items_of(fn, json_of(reply.text)):
        company = _debarred_of(fn, item)
        if company is not None:
            out.append(company)
    return out
