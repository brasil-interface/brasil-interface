# Copyright 2023-2026 Pietro Bondioli
"""TransfereGov special transfer action plans without bank data (transferegov.R1 to R8)."""

import math
import re
from dataclasses import dataclass
from typing import Final

from brasil_interface_apis._decimal import count_of, decimal_of
from brasil_interface_apis._text import trim, within_cap
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError, bad_argument
from brasil_interface_apis.http import (
    NOT_FOUND_STATUS,
    client_of,
    field_of,
    get,
    items_of,
    json_of,
    object_of,
    text_field,
    text_or_null,
)

__all__ = [
    "ActionPlan",
    "ActionPlanPage",
    "ActionPlanQuery",
    "list_action_plans",
]

_BASE_URL: Final = "https://api.transferegov.gestao.gov.br"
_PATH: Final = "/transferenciasespeciais/plano_acao_especial"
_PAGE_SIZE: Final = 100
_YEAR_MIN: Final = 2020
_YEAR_MAX: Final = 9999
_PAGE_MAX: Final = 1_000_000
_CNPJ_RE: Final = re.compile(r"[0-9A-Za-z]{12}[0-9]{2}")
_SEPARATORS_RE: Final = re.compile(r"[./\- ]")
_SELECT: Final = (
    "id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao,"
    "situacao_plano_acao,cnpj_beneficiario_plano_acao,nome_beneficiario_plano_acao,"
    "uf_beneficiario_plano_acao,nome_parlamentar_emenda_plano_acao,"
    "ano_emenda_parlamentar_plano_acao,codigo_parlamentar_emenda_plano_acao,"
    "sequencial_emenda_parlamentar_plano_acao,numero_emenda_parlamentar_plano_acao,"
    "codigo_emenda_parlamentar_formatado_plano_acao,"
    "codigo_descricao_areas_politicas_publicas_plano_acao,"
    "descricao_programacao_orcamentaria_plano_acao,motivo_impedimento_plano_acao,"
    "valor_custeio_plano_acao,valor_investimento_plano_acao,id_programa"
)


@dataclass(frozen=True, slots=True)
class ActionPlanQuery:
    """Filter and paging options for `list_action_plans` (DEC-666)."""

    year: int | None = None
    beneficiary_cnpj: str | None = None
    page: int | None = None


@dataclass(frozen=True, slots=True)
class ActionPlan:
    """One special transfer action plan without bank, branch or account fields (DEC-665)."""

    id: int
    code: str
    year: int
    modality: str
    status: str
    beneficiary_cnpj: str
    beneficiary_name: str
    beneficiary_uf: str
    parliamentarian_name: str
    amendment_year: str
    parliamentarian_code: str
    amendment_sequence: int
    amendment_number: str
    amendment_formatted_code: str
    policy_areas: str | None
    budget_description: str | None
    impediment_reason: str | None
    current_expense_amount: str
    investment_amount: str
    program_id: int


@dataclass(frozen=True, slots=True)
class ActionPlanPage:
    """One page of action plans with lookahead `has_more` (DEC-667)."""

    items: list[ActionPlan]
    has_more: bool


def _whole_in(fn: str, field: str, value: object, low: int, high: int) -> int:
    """Return an integer query field checked against [low, high] (transferegov.R1)."""
    if isinstance(value, bool):
        raise bad_argument(fn, field, "transferegov.R1", f"{field} must be an integer")
    if isinstance(value, int):
        number = value
    elif isinstance(value, float) and math.isfinite(value) and value.is_integer():
        number = int(value)
    else:
        raise bad_argument(fn, field, "transferegov.R1", f"{field} must be an integer")
    if number < low or number > high:
        msg = f"{field} must be between {low} and {high}"
        raise bad_argument(fn, field, "transferegov.R1", msg)
    return number


def _cnpj_of(fn: str, value: object) -> str:
    """Normalize and check beneficiaryCnpj shape (transferegov.R1, DEC-668)."""
    if not isinstance(value, str):
        msg = "beneficiaryCnpj must be a string"
        raise bad_argument(fn, "beneficiaryCnpj", "transferegov.R1", msg)
    if not within_cap(value):
        msg = "beneficiaryCnpj is over 256 code points"
        raise bad_argument(fn, "beneficiaryCnpj", "transferegov.R1", msg)
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        msg = "beneficiaryCnpj is not valid text"
        raise bad_argument(fn, "beneficiaryCnpj", "transferegov.R1", msg) from None
    cleaned = _SEPARATORS_RE.sub("", trim(value))
    if not _CNPJ_RE.fullmatch(cleaned):
        msg = "beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits"
        raise bad_argument(fn, "beneficiaryCnpj", "transferegov.R1", msg)
    return cleaned.upper()


def _query_of(fn: str, query: object) -> tuple[int | None, str | None, int]:
    """Validate ActionPlanQuery in check order (transferegov.R1, R8)."""
    if not isinstance(query, ActionPlanQuery):
        raise bad_argument(fn, "query", "transferegov.R1", "query must be an ActionPlanQuery")
    year = None if query.year is None else _whole_in(fn, "year", query.year, _YEAR_MIN, _YEAR_MAX)
    cnpj = None if query.beneficiary_cnpj is None else _cnpj_of(fn, query.beneficiary_cnpj)
    page = 1 if query.page is None else _whole_in(fn, "page", query.page, 1, _PAGE_MAX)
    return year, cnpj, page


def _action_plan_of(fn: str, item: object) -> ActionPlan:
    """Map one PostgREST row to ActionPlan (transferegov.R3)."""
    raw = object_of(fn, item)
    field_of(fn, raw, "valor_custeio_plano_acao")
    field_of(fn, raw, "valor_investimento_plano_acao")
    return ActionPlan(
        id=count_of(fn, raw, "id_plano_acao"),
        code=text_field(fn, raw, "codigo_plano_acao"),
        year=count_of(fn, raw, "ano_plano_acao"),
        modality=text_field(fn, raw, "modalidade_plano_acao"),
        status=text_field(fn, raw, "situacao_plano_acao"),
        beneficiary_cnpj=text_field(fn, raw, "cnpj_beneficiario_plano_acao"),
        beneficiary_name=text_field(fn, raw, "nome_beneficiario_plano_acao"),
        beneficiary_uf=text_field(fn, raw, "uf_beneficiario_plano_acao"),
        parliamentarian_name=text_field(fn, raw, "nome_parlamentar_emenda_plano_acao"),
        amendment_year=text_field(fn, raw, "ano_emenda_parlamentar_plano_acao"),
        parliamentarian_code=text_field(fn, raw, "codigo_parlamentar_emenda_plano_acao"),
        amendment_sequence=count_of(fn, raw, "sequencial_emenda_parlamentar_plano_acao"),
        amendment_number=text_field(fn, raw, "numero_emenda_parlamentar_plano_acao"),
        amendment_formatted_code=text_field(
            fn,
            raw,
            "codigo_emenda_parlamentar_formatado_plano_acao",
        ),
        policy_areas=text_or_null(fn, raw, "codigo_descricao_areas_politicas_publicas_plano_acao"),
        budget_description=text_or_null(fn, raw, "descricao_programacao_orcamentaria_plano_acao"),
        impediment_reason=text_or_null(fn, raw, "motivo_impedimento_plano_acao"),
        current_expense_amount=decimal_of(fn, raw, "valor_custeio_plano_acao"),
        investment_amount=decimal_of(fn, raw, "valor_investimento_plano_acao"),
        program_id=count_of(fn, raw, "id_programa"),
    )


def list_action_plans(
    query: ActionPlanQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> ActionPlanPage:
    """Return one page of TransfereGov special transfer action plans without bank data."""
    fn = "transferegov.listActionPlans"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    year, cnpj, page = _query_of(fn, query)
    params = [f"select={_SELECT}"]
    if year is not None:
        params.append(f"ano_plano_acao=eq.{year}")
    if cnpj is not None:
        params.append(f"cnpj_beneficiario_plano_acao=eq.{cnpj}")
    params.extend(
        [
            "order=id_plano_acao.asc",
            f"limit={_PAGE_SIZE + 1}",
            f"offset={(page - 1) * _PAGE_SIZE}",
        ],
    )
    reply = get(client, f"{_PATH}?{'&'.join(params)}")
    if reply.status == NOT_FOUND_STATUS:
        msg = f"{fn}: HTTP 404"
        raise BrasilInterfaceApiError(ApiErrorKind.NOT_FOUND, fn, msg, rule="transferegov.R6")
    rows = [_action_plan_of(fn, row) for row in items_of(fn, json_of(reply.text))]
    has_more = len(rows) > _PAGE_SIZE
    return ActionPlanPage(items=rows[:_PAGE_SIZE] if has_more else rows, has_more=has_more)
