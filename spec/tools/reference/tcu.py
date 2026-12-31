"""Reference client for tcu.listRulings and tcu.listDebarredCompanies (domains/tcu/rules.pt-br.md)."""

import datetime as dt
import re
from typing import Any, cast

from network import NOT_FOUND, Http, base_url, get, post
from norm import RefError

MAX_OFFSET = 2**53 - 1
MAX_LIMIT = 100
RULINGS_BASE = "https://dados-abertos.apps.tcu.gov.br"
RULINGS_PATH = "/api/acordao/recupera-acordaos"
DEBARRED_BASE = "https://certidoes.apps.tcu.gov.br"
DEBARRED_PATH = "/api/publico/responsaveis-inidoneos"
BR_DATE = re.compile(r"^([0-9]{2})/([0-9]{2})/([0-9]{4})$")


def br_date(row: dict[str, Any], name: str) -> str:
    """Convert DD/MM/YYYY in a required string field to ISO YYYY-MM-DD, else upstream (C-SIG-10)."""
    value = text_field(row, name)
    match = BR_DATE.fullmatch(value)
    if match is None:
        raise RefError(kind="upstream")
    day, month, year = (int(g) for g in match.groups())
    try:
        return dt.date(year, month, day).isoformat()
    except ValueError:
        raise RefError(kind="upstream") from None


def text_field(row: dict[str, Any], name: str) -> str:
    """Return a required string field, else upstream."""
    if name not in row or not isinstance(row[name], str):
        raise RefError(kind="upstream")
    return cast("str", row[name])


def opt_text(row: dict[str, Any], name: str) -> str | None:
    """Return a required key holding a string or None, else upstream."""
    if name not in row:
        raise RefError(kind="upstream")
    value = row[name]
    if value is None:
        return None
    if not isinstance(value, str):
        raise RefError(kind="upstream")
    return value


def check_int(raw: object, lo: int, hi: int) -> int:
    """Validate an integer parameter (tcu.R1, tcu.R2)."""
    if isinstance(raw, bool) or not isinstance(raw, int):
        raise RefError(kind="invalid_input")
    if raw < lo or raw > hi:
        raise RefError(kind="invalid_argument")
    return raw


def ruling(item: object) -> dict[str, Any]:
    """Map one TCU ruling JSON object (tcu.R3)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    return {
        "key": text_field(row, "key"),
        "type": text_field(row, "tipo"),
        "year": text_field(row, "anoAcordao"),
        "title": text_field(row, "titulo"),
        "number": text_field(row, "numeroAcordao"),
        "minutesNumber": opt_text(row, "numeroAta"),
        "panel": text_field(row, "colegiado"),
        "sessionDate": br_date(row, "dataSessao"),
        "rapporteur": text_field(row, "relator"),
        "status": text_field(row, "situacao"),
        "summary": opt_text(row, "sumario"),
        "file": opt_text(row, "urlArquivo"),
        "pdf": opt_text(row, "urlArquivoPdf"),
        "link": opt_text(row, "urlAcordao"),
    }


def debarred_company(item: object) -> dict[str, Any] | None:
    """Map one CNPJ debarred row, or None to skip non-CNPJ rows (tcu.R7)."""
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    row = cast("dict[str, Any]", item)
    if text_field(row, "tipoRegistro") != "CNPJ":
        return None
    return {
        "caseNumber": text_field(row, "numeroProcessoFormatado"),
        "name": text_field(row, "nome"),
        "cnpj": opt_text(row, "numeroRegistro"),
        "municipality": opt_text(row, "municipio"),
        "state": opt_text(row, "uf"),
        "rulingNumber": text_field(row, "numeroAcordaoFormatado"),
        "rulingDate": br_date(row, "dataAcordao"),
        "finalJudgmentDate": br_date(row, "dataTransitoEmJulgado"),
        "sanctionEndDate": br_date(row, "dataFinalSancao"),
        "deliberations": text_field(row, "linkDeliberacoesProcesso"),
        "tracking": text_field(row, "linkAcompanhamentoProcesso"),
    }


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object]:
    """Answer one tcu case."""
    del contract
    op = case["fn"].split(".")[1]
    opts: dict[str, Any] = case.get("options") or {}
    if op == "listRulings":
        base = base_url(opts, RULINGS_BASE)
        a = case["args"]
        offset = check_int(a[0], 0, MAX_OFFSET)
        limit = check_int(a[1], 1, MAX_LIMIT)
        url = f"{base}{RULINGS_PATH}?inicio={offset}&quantidade={limit}"
        status, body = get(http, url, also=(NOT_FOUND,))
        if status == NOT_FOUND:
            raise RefError(kind="not_found")
        if not isinstance(body, list):
            raise RefError(kind="upstream")
        return {"returns": [ruling(item) for item in body]}
    base = base_url(opts, DEBARRED_BASE)
    status, body = post(http, f"{base}{DEBARRED_PATH}", also=(NOT_FOUND,))
    if status == NOT_FOUND:
        raise RefError(kind="not_found")
    if not isinstance(body, list):
        raise RefError(kind="upstream")
    out = [mapped for item in body if (mapped := debarred_company(item)) is not None]
    return {"returns": out}
