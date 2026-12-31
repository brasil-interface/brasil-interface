# Copyright 2023-2026 Pietro Bondioli
"""Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (siconfi.R1 to R10)."""

import urllib.parse
from dataclasses import dataclass
from typing import Final, Literal, cast

from brasil_interface_apis._decimal import count_of, decimal_of
from brasil_interface_apis._text import check_text, trim, within_cap
from brasil_interface_apis.errors import (
    ApiErrorKind,
    BrasilInterfaceApiError,
    bad_argument,
    bad_input,
)
from brasil_interface_apis.http import (
    NOT_FOUND_STATUS,
    Client,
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
    "DcaEntry",
    "DcaQuery",
    "RgfEntry",
    "RgfQuery",
    "RreoEntry",
    "RreoQuery",
    "SiconfiEntity",
    "get_dca",
    "get_rgf",
    "get_rreo",
    "list_entities",
]

StatementType = Literal["standard", "simplified"]
Periodicity = Literal["quadrimestral", "semestral"]

_BASE_URL: Final = "https://apidatalake.tesouro.gov.br"
_PREFIX: Final = "/ords/siconfi/tt"
_MAX_PAGES: Final = 20
_YEAR_MIN: Final = 1
_YEAR_MAX: Final = 9999
_ENTITY_MIN: Final = 1
_ENTITY_MAX: Final = 9_999_999
_RGF_Q_MAX: Final = 3
_RGF_S_MAX: Final = 2
_RREO_MAX: Final = 6
_POWERS: Final = frozenset(["E", "L", "J", "M", "D"])
_RREO_STATEMENTS: Final[dict[str, str]] = {"standard": "RREO", "simplified": "RREO Simplificado"}
_RGF_STATEMENTS: Final[dict[str, str]] = {"standard": "RGF", "simplified": "RGF Simplificado"}
_PERIODICITIES: Final[dict[str, str]] = {"quadrimestral": "Q", "semestral": "S"}


@dataclass(frozen=True, slots=True)
class RreoQuery:
    """Input record for SICONFI `/rreo` (siconfi.R4, siconfi.R7)."""

    year: int
    period: int
    entity_code: int
    statement_type: StatementType | None = None
    annex: str | None = None


@dataclass(frozen=True, slots=True)
class RgfQuery:
    """Input record for SICONFI `/rgf` (siconfi.R5, siconfi.R7)."""

    year: int
    period: int
    entity_code: int
    power: str
    periodicity: Periodicity | None = None
    statement_type: StatementType | None = None
    annex: str | None = None


@dataclass(frozen=True, slots=True)
class DcaQuery:
    """Input record for SICONFI `/dca` (siconfi.R6, siconfi.R7)."""

    year: int
    entity_code: int
    annex: str | None = None


@dataclass(frozen=True, slots=True)
class SiconfiEntity:
    """One federative entity from SICONFI `/entes` (siconfi.R3)."""

    ibge_code: int
    name: str
    is_capital: bool
    region: str
    uf: str | None
    sphere: str
    year: int
    population: int
    cnpj: str


@dataclass(frozen=True, slots=True)
class RreoEntry:
    """One row from SICONFI `/rreo` (siconfi.R4)."""

    year: int
    statement_type: str
    period: int
    periodicity: str
    institution: str
    ibge_code: int
    uf: str
    population: int
    annex: str
    sphere: str
    label: str
    column: str
    account_code: str
    account: str
    value: str


@dataclass(frozen=True, slots=True)
class RgfEntry:
    """One row from SICONFI `/rgf` (siconfi.R5)."""

    year: int
    period: int
    periodicity: str
    institution: str
    ibge_code: int
    uf: str
    power: str
    population: int
    annex: str
    sphere: str
    label: str
    column: str
    account_code: str
    account: str
    value: str


@dataclass(frozen=True, slots=True)
class DcaEntry:
    """One row from SICONFI `/dca` (siconfi.R6)."""

    year: int
    institution: str
    ibge_code: int
    uf: str
    annex: str
    label: str
    column: str
    account_code: str
    account: str
    value: str
    population: int


def _upstream(fn: str, rule: str, message: str) -> BrasilInterfaceApiError:
    return BrasilInterfaceApiError(ApiErrorKind.UPSTREAM, fn, f"{fn}: {message}", rule=rule)


def _whole_arg(fn: str, field: str, rule: str, value: object, lo: int, hi: int) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise bad_input(fn, field, rule, f"{field} must be an integer")
    if value < lo or value > hi:
        raise bad_argument(fn, field, rule, f"{field} must be between {lo} and {hi}")
    return value


def _power_arg(fn: str, value: object) -> str:
    if not isinstance(value, str):
        raise bad_input(fn, "power", "siconfi.R5", "power must be a string")
    if not within_cap(value):
        raise bad_argument(fn, "power", "siconfi.R5", "power is longer than 256 code points")
    check_text(fn, "power", value)
    text = trim(value)
    if len(text) != 1 or text.upper() not in _POWERS:
        raise bad_argument(fn, "power", "siconfi.R5", "power must be E, L, J, M or D")
    return text.upper()


def _annex_opt(fn: str, value: object) -> str | None:
    if value is None:
        return None
    if not isinstance(value, str):
        raise bad_argument(fn, "annex", "siconfi.R7", "annex must be a string")
    if not within_cap(value):
        raise bad_argument(fn, "annex", "siconfi.R7", "annex is longer than 256 code points")
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        raise bad_argument(fn, "annex", "siconfi.R7", "annex must be valid text") from None
    text = trim(value)
    if not text:
        raise bad_argument(fn, "annex", "siconfi.R7", "annex is empty")
    return text


def _check_query[T](fn: str, rule: str, cls: type[T], query: object) -> T:
    if not isinstance(query, cls):
        raise bad_argument(fn, "query", rule, f"query must be a {cls.__name__}")
    return query


def _choice_opt(
    fn: str,
    field: str,
    rule: str,
    value: object,
    fallback: str,
    allowed: dict[str, str],
) -> str:
    chosen = fallback if value is None else value
    if not isinstance(chosen, str) or chosen not in allowed:
        raise bad_argument(fn, field, rule, f"invalid {field}")
    return chosen


def _capital_of(fn: str, value: str) -> bool:
    text = trim(value)
    if text == "1":
        return True
    if text == "0":
        return False
    raise _upstream(fn, "siconfi.R3", "invalid capital flag")


def _fetch_all(fn: str, client: Client, path: str) -> list[object]:
    out: list[object] = []
    offset = 0
    sep = "&" if "?" in path else "?"
    for _ in range(_MAX_PAGES):
        page_path = path if offset == 0 else f"{path}{sep}offset={offset}"
        reply = get(client, page_path)
        if reply.status == NOT_FOUND_STATUS:
            raise BrasilInterfaceApiError(
                ApiErrorKind.NOT_FOUND,
                fn,
                f"{fn}: HTTP 404",
                rule="siconfi.R9",
            )
        body = json_of(reply.text)
        if not isinstance(body, dict) or not {"items", "hasMore"} <= body.keys():
            raise _upstream(fn, "siconfi.R2", "reply missing items or hasMore")
        raw = object_of(fn, cast("object", body))
        has_more = raw["hasMore"]
        if not isinstance(has_more, bool):
            raise _upstream(fn, "siconfi.R2", "hasMore must be a boolean")
        page_items = items_of(fn, field_of(fn, raw, "items"))
        if has_more and not page_items:
            raise _upstream(fn, "siconfi.R2", "empty page with hasMore=true")
        out.extend(page_items)
        if not has_more:
            return out
        offset += len(page_items)
    raise _upstream(fn, "siconfi.R2", "too many pages")


def _entity_of(fn: str, item: object) -> SiconfiEntity:
    raw = object_of(fn, item)
    return SiconfiEntity(
        ibge_code=count_of(fn, raw, "cod_ibge"),
        name=text_field(fn, raw, "ente"),
        is_capital=_capital_of(fn, text_field(fn, raw, "capital")),
        region=text_field(fn, raw, "regiao"),
        uf=text_or_null(fn, raw, "uf"),
        sphere=text_field(fn, raw, "esfera"),
        year=count_of(fn, raw, "exercicio"),
        population=count_of(fn, raw, "populacao"),
        cnpj=text_field(fn, raw, "cnpj"),
    )


def _rreo_of(fn: str, item: object) -> RreoEntry:
    raw = object_of(fn, item)
    return RreoEntry(
        year=count_of(fn, raw, "exercicio"),
        statement_type=text_field(fn, raw, "demonstrativo"),
        period=count_of(fn, raw, "periodo"),
        periodicity=text_field(fn, raw, "periodicidade"),
        institution=text_field(fn, raw, "instituicao"),
        ibge_code=count_of(fn, raw, "cod_ibge"),
        uf=text_field(fn, raw, "uf"),
        population=count_of(fn, raw, "populacao"),
        annex=text_field(fn, raw, "anexo"),
        sphere=text_field(fn, raw, "esfera"),
        label=text_field(fn, raw, "rotulo"),
        column=text_field(fn, raw, "coluna"),
        account_code=text_field(fn, raw, "cod_conta"),
        account=text_field(fn, raw, "conta"),
        value=decimal_of(fn, raw, "valor"),
    )


def _rgf_of(fn: str, item: object) -> RgfEntry:
    raw = object_of(fn, item)
    return RgfEntry(
        year=count_of(fn, raw, "exercicio"),
        period=count_of(fn, raw, "periodo"),
        periodicity=text_field(fn, raw, "periodicidade"),
        institution=text_field(fn, raw, "instituicao"),
        ibge_code=count_of(fn, raw, "cod_ibge"),
        uf=text_field(fn, raw, "uf"),
        power=text_field(fn, raw, "co_poder"),
        population=count_of(fn, raw, "populacao"),
        annex=text_field(fn, raw, "anexo"),
        sphere=text_field(fn, raw, "esfera"),
        label=text_field(fn, raw, "rotulo"),
        column=text_field(fn, raw, "coluna"),
        account_code=text_field(fn, raw, "cod_conta"),
        account=text_field(fn, raw, "conta"),
        value=decimal_of(fn, raw, "valor"),
    )


def _dca_of(fn: str, item: object) -> DcaEntry:
    raw = object_of(fn, item)
    return DcaEntry(
        year=count_of(fn, raw, "exercicio"),
        institution=text_field(fn, raw, "instituicao"),
        ibge_code=count_of(fn, raw, "cod_ibge"),
        uf=text_field(fn, raw, "uf"),
        annex=text_field(fn, raw, "anexo"),
        label=text_field(fn, raw, "rotulo"),
        column=text_field(fn, raw, "coluna"),
        account_code=text_field(fn, raw, "cod_conta"),
        account=text_field(fn, raw, "conta"),
        value=decimal_of(fn, raw, "valor"),
        population=count_of(fn, raw, "populacao"),
    )


def list_entities(
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[SiconfiEntity]:
    """List the federative entities registered in SICONFI (`/entes`)."""
    fn = "siconfi.listEntities"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    return [_entity_of(fn, row) for row in _fetch_all(fn, client, f"{_PREFIX}/entes")]


def get_rreo(
    query: RreoQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[RreoEntry]:
    """Query rows from the Summary Budget Execution Report (`/rreo`)."""
    fn = "siconfi.getRreo"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    q = _check_query(fn, "siconfi.R4", RreoQuery, query)
    y = _whole_arg(fn, "year", "siconfi.R4", q.year, _YEAR_MIN, _YEAR_MAX)
    p = _whole_arg(fn, "period", "siconfi.R4", query.period, 1, _RREO_MAX)
    e = _whole_arg(fn, "entityCode", "siconfi.R4", query.entity_code, _ENTITY_MIN, _ENTITY_MAX)
    stmt = _choice_opt(
        fn,
        "statementType",
        "siconfi.R4",
        query.statement_type,
        "standard",
        _RREO_STATEMENTS,
    )
    clean_annex = _annex_opt(fn, query.annex)
    encoded_stmt = urllib.parse.quote(_RREO_STATEMENTS[stmt], safe="-._~")
    path = (
        f"{_PREFIX}/rreo?an_exercicio={y}&nr_periodo={p}"
        f"&co_tipo_demonstrativo={encoded_stmt}&id_ente={e}"
    )
    if clean_annex is not None:
        path += f"&no_anexo={urllib.parse.quote(clean_annex, safe='-._~')}"
    return [_rreo_of(fn, row) for row in _fetch_all(fn, client, path)]


def get_rgf(
    query: RgfQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[RgfEntry]:
    """Query rows from the Fiscal Management Report (`/rgf`)."""
    fn = "siconfi.getRgf"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    q = _check_query(fn, "siconfi.R5", RgfQuery, query)
    per = _choice_opt(
        fn,
        "periodicity",
        "siconfi.R5",
        q.periodicity,
        "quadrimestral",
        _PERIODICITIES,
    )
    y = _whole_arg(fn, "year", "siconfi.R5", q.year, _YEAR_MIN, _YEAR_MAX)
    p_max = _RGF_Q_MAX if per == "quadrimestral" else _RGF_S_MAX
    p = _whole_arg(fn, "period", "siconfi.R5", q.period, 1, p_max)
    e = _whole_arg(fn, "entityCode", "siconfi.R5", q.entity_code, _ENTITY_MIN, _ENTITY_MAX)
    pw = _power_arg(fn, q.power)
    stmt = _choice_opt(
        fn,
        "statementType",
        "siconfi.R5",
        q.statement_type,
        "standard",
        _RGF_STATEMENTS,
    )
    clean_annex = _annex_opt(fn, q.annex)
    encoded_stmt = urllib.parse.quote(_RGF_STATEMENTS[stmt], safe="-._~")
    path = (
        f"{_PREFIX}/rgf?an_exercicio={y}&in_periodicidade={_PERIODICITIES[per]}"
        f"&nr_periodo={p}&co_tipo_demonstrativo={encoded_stmt}&co_poder={pw}&id_ente={e}"
    )
    if clean_annex is not None:
        path += f"&no_anexo={urllib.parse.quote(clean_annex, safe='-._~')}"
    return [_rgf_of(fn, row) for row in _fetch_all(fn, client, path)]


def get_dca(
    query: DcaQuery,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[DcaEntry]:
    """Query rows from the Annual Accounts Statement (`/dca`)."""
    fn = "siconfi.getDca"
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    q = _check_query(fn, "siconfi.R6", DcaQuery, query)
    y = _whole_arg(fn, "year", "siconfi.R6", q.year, _YEAR_MIN, _YEAR_MAX)
    e = _whole_arg(fn, "entityCode", "siconfi.R6", q.entity_code, _ENTITY_MIN, _ENTITY_MAX)
    clean_annex = _annex_opt(fn, q.annex)
    path = f"{_PREFIX}/dca?an_exercicio={y}&id_ente={e}"
    if clean_annex is not None:
        path += f"&no_anexo={urllib.parse.quote(clean_annex, safe='-._~')}"
    return [_dca_of(fn, row) for row in _fetch_all(fn, client, path)]
