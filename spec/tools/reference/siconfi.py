"""Reference client for siconfi.* (domains/siconfi/rules.pt-br.md), run against recorded fixtures."""

from typing import Any, cast
from urllib.parse import quote

from network import NOT_FOUND, Http, base_url, get
from norm import CAP, RefError, decimal_text, is_digits, trim

DEFAULT_BASE = "https://apidatalake.tesouro.gov.br"
PREFIX = "/ords/siconfi/tt"
MAX_PAGES = 20
WHOLE_MAX = 2**53 - 1
YEAR_MIN, YEAR_MAX = 1, 9999
ENTITY_MIN, ENTITY_MAX = 1, 9_999_999
POWERS = frozenset(["E", "L", "J", "M", "D"])
RREO_STATEMENTS = {"standard": "RREO", "simplified": "RREO Simplificado"}
RGF_STATEMENTS = {"standard": "RGF", "simplified": "RGF Simplificado"}
PERIODICITIES = {"quadrimestral": "Q", "semestral": "S"}


def _whole_arg(raw: object, lo: int, hi: int) -> int:
    if isinstance(raw, bool) or not isinstance(raw, int):
        raise RefError(kind="invalid_input")
    if raw < lo or raw > hi:
        raise RefError(kind="invalid_argument")
    return raw


def _power_arg(raw: object) -> str:
    if not isinstance(raw, str):
        raise RefError(kind="invalid_input")
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_input") from None
    p = trim(raw)
    if len(p) != 1:
        raise RefError(kind="invalid_argument")
    up = p.upper()
    if up not in POWERS:
        raise RefError(kind="invalid_argument")
    return up


def _annex_opt(opts: dict[str, Any]) -> str | None:
    if "annex" not in opts:
        return None
    raw = opts["annex"]
    if not isinstance(raw, str):
        raise RefError(kind="invalid_argument")
    if len(raw) > CAP:
        raise RefError(kind="invalid_argument")
    try:
        raw.encode("utf-8")
    except UnicodeEncodeError:
        raise RefError(kind="invalid_argument") from None
    text = trim(raw)
    if not text:
        raise RefError(kind="invalid_argument")
    return text


def _present(row: dict[str, Any], key: str) -> object:
    if key not in row:
        raise RefError(kind="upstream")
    return row[key]


def _req_str(row: dict[str, Any], key: str) -> str:
    v = _present(row, key)
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def _opt_str(row: dict[str, Any], key: str) -> str | None:
    v = _present(row, key)
    if v is None:
        return None
    if not isinstance(v, str):
        raise RefError(kind="upstream")
    return v


def _req_count(row: dict[str, Any], key: str) -> int:
    v = _present(row, key)
    text = decimal_text(v)
    if not is_digits(text) or int(text) > WHOLE_MAX:
        raise RefError(kind="upstream")
    return int(text)


def _req_decimal(row: dict[str, Any], key: str) -> str:
    return decimal_text(_present(row, key))


def _row(item: object) -> dict[str, Any]:
    if not isinstance(item, dict):
        raise RefError(kind="upstream")
    return cast("dict[str, Any]", item)


def _fetch_all(http: Http, url: str) -> list[object]:
    """Fetch all ORDS pages, ignoring links[].href and appending offset on hasMore=true (DEC-521)."""
    items: list[object] = []
    offset = 0
    sep = "&" if "?" in url else "?"
    for _ in range(MAX_PAGES):
        page_url = url if offset == 0 else f"{url}{sep}offset={offset}"
        status, body = get(http, page_url, also=(NOT_FOUND,))
        if status == NOT_FOUND:
            raise RefError(kind="not_found")
        if not isinstance(body, dict):
            raise RefError(kind="upstream")
        d = cast("dict[str, Any]", body)
        page_items = d.get("items")
        has_more = d.get("hasMore")
        if not isinstance(page_items, list) or not isinstance(has_more, bool):
            raise RefError(kind="upstream")
        rows = cast("list[object]", page_items)
        if has_more and len(rows) == 0:
            raise RefError(kind="upstream")
        items.extend(rows)
        if not has_more:
            return items
        offset += len(rows)
    raise RefError(kind="upstream")


def _entity(item: object) -> dict[str, Any]:
    row = _row(item)
    cap_raw = trim(_req_str(row, "capital"))
    if cap_raw == "1":
        is_cap = True
    elif cap_raw == "0":
        is_cap = False
    else:
        raise RefError(kind="upstream")
    return {
        "ibgeCode": _req_count(row, "cod_ibge"),
        "name": _req_str(row, "ente"),
        "isCapital": is_cap,
        "region": _req_str(row, "regiao"),
        "uf": _opt_str(row, "uf"),
        "sphere": _req_str(row, "esfera"),
        "year": _req_count(row, "exercicio"),
        "population": _req_count(row, "populacao"),
        "cnpj": _req_str(row, "cnpj"),
    }


def _rreo_entry(item: object) -> dict[str, Any]:
    row = _row(item)
    return {
        "year": _req_count(row, "exercicio"),
        "statementType": _req_str(row, "demonstrativo"),
        "period": _req_count(row, "periodo"),
        "periodicity": _req_str(row, "periodicidade"),
        "institution": _req_str(row, "instituicao"),
        "ibgeCode": _req_count(row, "cod_ibge"),
        "uf": _req_str(row, "uf"),
        "population": _req_count(row, "populacao"),
        "annex": _req_str(row, "anexo"),
        "sphere": _req_str(row, "esfera"),
        "label": _req_str(row, "rotulo"),
        "column": _req_str(row, "coluna"),
        "accountCode": _req_str(row, "cod_conta"),
        "account": _req_str(row, "conta"),
        "value": _req_decimal(row, "valor"),
    }


def _rgf_entry(item: object) -> dict[str, Any]:
    row = _row(item)
    return {
        "year": _req_count(row, "exercicio"),
        "period": _req_count(row, "periodo"),
        "periodicity": _req_str(row, "periodicidade"),
        "institution": _req_str(row, "instituicao"),
        "ibgeCode": _req_count(row, "cod_ibge"),
        "uf": _req_str(row, "uf"),
        "power": _req_str(row, "co_poder"),
        "population": _req_count(row, "populacao"),
        "annex": _req_str(row, "anexo"),
        "sphere": _req_str(row, "esfera"),
        "label": _req_str(row, "rotulo"),
        "column": _req_str(row, "coluna"),
        "accountCode": _req_str(row, "cod_conta"),
        "account": _req_str(row, "conta"),
        "value": _req_decimal(row, "valor"),
    }


def _dca_entry(item: object) -> dict[str, Any]:
    row = _row(item)
    return {
        "year": _req_count(row, "exercicio"),
        "institution": _req_str(row, "instituicao"),
        "ibgeCode": _req_count(row, "cod_ibge"),
        "uf": _req_str(row, "uf"),
        "annex": _req_str(row, "anexo"),
        "label": _req_str(row, "rotulo"),
        "column": _req_str(row, "coluna"),
        "accountCode": _req_str(row, "cod_conta"),
        "account": _req_str(row, "conta"),
        "value": _req_decimal(row, "valor"),
        "population": _req_count(row, "populacao"),
    }


def _choice(raw: object, allowed: dict[str, str]) -> str:
    if not isinstance(raw, str) or raw not in allowed:
        raise RefError(kind="invalid_argument")
    return allowed[raw]


def _enc(value: str) -> str:
    return quote(value, safe="-._~")


def answer(contract: dict[str, Any], case: dict[str, Any], http: Http) -> dict[str, object]:
    """Answer one siconfi.* case against its fixture."""
    del contract
    op = case["fn"].split(".")[1]
    a = case["args"]
    opts: dict[str, Any] = case.get("options") or {}
    base = base_url(opts, DEFAULT_BASE)

    if op == "listEntities":
        return {"returns": [_entity(x) for x in _fetch_all(http, f"{base}{PREFIX}/entes")]}

    if op == "getRreo":
        stmt = _choice(opts.get("statementType", "standard"), RREO_STATEMENTS)
        annex = _annex_opt(opts)
        year = _whole_arg(a[0], YEAR_MIN, YEAR_MAX)
        period = _whole_arg(a[1], 1, 6)
        entity_code = _whole_arg(a[2], ENTITY_MIN, ENTITY_MAX)
        url = (
            f"{base}{PREFIX}/rreo?an_exercicio={year}&nr_periodo={period}"
            f"&co_tipo_demonstrativo={_enc(stmt)}&id_ente={entity_code}"
        )
        if annex is not None:
            url += f"&no_anexo={_enc(annex)}"
        return {"returns": [_rreo_entry(x) for x in _fetch_all(http, url)]}

    if op == "getRgf":
        periodicity = _choice(opts.get("periodicity", "quadrimestral"), PERIODICITIES)
        stmt = _choice(opts.get("statementType", "standard"), RGF_STATEMENTS)
        annex = _annex_opt(opts)
        year = _whole_arg(a[0], YEAR_MIN, YEAR_MAX)
        period_max = 3 if periodicity == "Q" else 2
        period = _whole_arg(a[1], 1, period_max)
        entity_code = _whole_arg(a[2], ENTITY_MIN, ENTITY_MAX)
        power = _power_arg(a[3])
        url = (
            f"{base}{PREFIX}/rgf?an_exercicio={year}&in_periodicidade={periodicity}"
            f"&nr_periodo={period}&co_tipo_demonstrativo={_enc(stmt)}"
            f"&co_poder={power}&id_ente={entity_code}"
        )
        if annex is not None:
            url += f"&no_anexo={_enc(annex)}"
        return {"returns": [_rgf_entry(x) for x in _fetch_all(http, url)]}

    if op == "getDca":
        annex = _annex_opt(opts)
        year = _whole_arg(a[0], YEAR_MIN, YEAR_MAX)
        entity_code = _whole_arg(a[1], ENTITY_MIN, ENTITY_MAX)
        url = f"{base}{PREFIX}/dca?an_exercicio={year}&id_ente={entity_code}"
        if annex is not None:
            url += f"&no_anexo={_enc(annex)}"
        return {"returns": [_dca_entry(x) for x in _fetch_all(http, url)]}

    raise ValueError(op)
