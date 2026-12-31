"""Reference client for transferegov.listActionPlans (domains/transferegov/rules.pt-br.md)."""

import math
import re
from typing import Any, cast

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, decimal_text, is_digits, trim

WHOLE_MAX = 2**53 - 1
PAGE_SIZE = 100
YEAR_MIN = 2020
YEAR_MAX = 9999
PAGE_MAX = 1_000_000
CNPJ_RE = re.compile(r"[0-9A-Za-z]{12}[0-9]{2}")
SEPARATORS = re.compile(r"[./\- ]")
QUERY_KEYS = {"year", "beneficiaryCnpj", "page"}
PATH = "/transferenciasespeciais/plano_acao_especial"
SELECT = (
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


def whole_in(value: object, low: int, high: int) -> int:
    """Return an integer query field checked against [low, high] (transferegov.R1)."""
    if isinstance(value, bool):
        raise RefError(kind="invalid_argument")
    if isinstance(value, int):
        n = value
    elif isinstance(value, float) and math.isfinite(value) and value.is_integer():
        n = int(value)
    else:
        raise RefError(kind="invalid_argument")
    if n < low or n > high:
        raise RefError(kind="invalid_argument")
    return n


def cnpj_of(value: object) -> str:
    """Normalize and validate beneficiaryCnpj shape (transferegov.R1, DEC-668)."""
    if not isinstance(value, str):
        raise RefError(kind="invalid_argument")
    if len(value) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_argument") from None
    cleaned = SEPARATORS.sub("", trim(value))
    if not CNPJ_RE.fullmatch(cleaned):
        raise RefError(kind="invalid_argument")
    return cleaned.upper()


def query_of(raw: object) -> tuple[int | None, str | None, int]:
    """Validate ActionPlanQuery in check order (transferegov.R1, R8)."""
    if not isinstance(raw, dict):
        raise RefError(kind="invalid_argument")
    data = cast("dict[str, Any]", raw)
    for key in data:
        if key not in QUERY_KEYS:
            raise RefError(kind="invalid_argument")
    year_raw = data.get("year")
    year = None if year_raw is None else whole_in(year_raw, YEAR_MIN, YEAR_MAX)
    cnpj_raw = data.get("beneficiaryCnpj")
    cnpj = None if cnpj_raw is None else cnpj_of(cnpj_raw)
    page_raw = data.get("page")
    page = 1 if page_raw is None else whole_in(page_raw, 1, PAGE_MAX)
    return year, cnpj, page


def present(row: dict[str, Any], name: str) -> object:
    """Return a required key from a row, or raise upstream (transferegov.R3)."""
    if name not in row:
        raise RefError(kind="upstream")
    return row[name]


def text_field(row: dict[str, Any], name: str, *, required: bool) -> str | None:
    """Return a text field (or None when optional and null) (transferegov.R3)."""
    v = present(row, name)
    if v is None and not required:
        return None
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def count_field(row: dict[str, Any], name: str) -> int:
    """Return a whole JSON number in [0, 2^53 - 1] (transferegov.R3)."""
    text = decimal_text(present(row, name))
    if not is_digits(text) or int(text) > WHOLE_MAX:
        raise RefError(kind="upstream")
    return int(text)


def action_plan(item: object) -> dict[str, Any]:
    """Map one PostgREST row to ActionPlan (transferegov.R3)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "id": count_field(row, "id_plano_acao"),
        "code": text_field(row, "codigo_plano_acao", required=True),
        "year": count_field(row, "ano_plano_acao"),
        "modality": text_field(row, "modalidade_plano_acao", required=True),
        "status": text_field(row, "situacao_plano_acao", required=True),
        "beneficiaryCnpj": text_field(row, "cnpj_beneficiario_plano_acao", required=True),
        "beneficiaryName": text_field(row, "nome_beneficiario_plano_acao", required=True),
        "beneficiaryUf": text_field(row, "uf_beneficiario_plano_acao", required=True),
        "parliamentarianName": text_field(row, "nome_parlamentar_emenda_plano_acao", required=True),
        "amendmentYear": text_field(row, "ano_emenda_parlamentar_plano_acao", required=True),
        "parliamentarianCode": text_field(row, "codigo_parlamentar_emenda_plano_acao", required=True),
        "amendmentSequence": count_field(row, "sequencial_emenda_parlamentar_plano_acao"),
        "amendmentNumber": text_field(row, "numero_emenda_parlamentar_plano_acao", required=True),
        "amendmentFormattedCode": text_field(row, "codigo_emenda_parlamentar_formatado_plano_acao", required=True),
        "policyAreas": text_field(row, "codigo_descricao_areas_politicas_publicas_plano_acao", required=False),
        "budgetDescription": text_field(row, "descricao_programacao_orcamentaria_plano_acao", required=False),
        "impedimentReason": text_field(row, "motivo_impedimento_plano_acao", required=False),
        "currentExpenseAmount": decimal_text(present(row, "valor_custeio_plano_acao")),
        "investmentAmount": decimal_text(present(row, "valor_investimento_plano_acao")),
        "programId": count_field(row, "id_programa"),
    }


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object]:
    """Answer one transferegov.listActionPlans case (options first, then query: R8)."""
    del contract
    opts: dict[str, Any] = case.get("options") or {}
    base = base_url(opts, "https://api.transferegov.gestao.gov.br")
    year, cnpj, page = query_of(case["args"][0])
    params = [f"select={SELECT}"]
    if year is not None:
        params.append(f"ano_plano_acao=eq.{year}")
    if cnpj is not None:
        params.append(f"cnpj_beneficiario_plano_acao=eq.{cnpj}")
    params += ["order=id_plano_acao.asc", f"limit={PAGE_SIZE + 1}", f"offset={(page - 1) * PAGE_SIZE}"]
    url = f"{base}{PATH}?{'&'.join(params)}"
    status, body = get(http, url, also=(NOT_FOUND,))
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    if not isinstance(body, list):
        raise RefError(kind="upstream")
    rows = [action_plan(item) for item in cast("list[object]", body)]
    has_more = len(rows) > PAGE_SIZE
    items = rows[:PAGE_SIZE]
    return {"returns": {"items": items, "hasMore": has_more}}
