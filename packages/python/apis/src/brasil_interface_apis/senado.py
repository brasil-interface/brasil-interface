# Copyright 2023-2026 Pietro Bondioli
"""Senado Federal Open Data API client (senado.R1 to R10)."""

from dataclasses import dataclass
from typing import Final

from brasil_interface_apis._isodate import parse_day
from brasil_interface_apis.errors import (
    ApiErrorKind,
    BrasilInterfaceApiError,
    bad_argument,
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
)

__all__ = [
    "Matter",
    "Senator",
    "get_matter",
    "get_senator",
    "list_senators",
]

_BASE_URL: Final = "https://legis.senado.leg.br"


@dataclass(frozen=True, slots=True)
class Senator:
    """Public identification details of a senator (senado.R5, senado.R6, DEC-512)."""

    code: str
    name: str
    full_name: str
    gender: str
    party: str | None
    uf: str
    photo_url: str | None
    page_url: str | None
    email: str | None


@dataclass(frozen=True, slots=True)
class Matter:
    """Identification and basic details of a legislative matter (senado.R7)."""

    code: str
    identification: str
    subtype: str
    subtype_description: str
    number: str
    year: str
    in_progress: bool
    summary: str | None
    author: str | None
    presented_on: str | None


def _code_of(fn: str, value: object) -> int:
    """Validate a Senado numeric code (senado.R1, DEC-512)."""
    if type(value) is not int or value < 1 or value > MAX_SAFE_INTEGER:
        raise bad_argument(fn, "code", "senado.R1", "code must be an integer from 1 to 2^53 - 1")
    return value


def _req_str(fn: str, obj: dict[str, object], key: str) -> str:
    value = obj.get(key)
    if not isinstance(value, str):
        raise mismatch(fn)
    return value


def _opt_str(fn: str, obj: dict[str, object], key: str) -> str | None:
    value = obj.get(key)
    if value is None:
        return None
    if not isinstance(value, str):
        raise mismatch(fn)
    return value


def _opt_date(fn: str, obj: dict[str, object], key: str) -> str | None:
    text = _opt_str(fn, obj, key)
    if text is None:
        return None
    if parse_day(text) is None:
        raise mismatch(fn)
    return text


def _senator_of(fn: str, holder: object) -> Senator:
    ip = object_of(fn, object_of(fn, holder).get("IdentificacaoParlamentar"))
    return Senator(
        code=_req_str(fn, ip, "CodigoParlamentar"),
        name=_req_str(fn, ip, "NomeParlamentar"),
        full_name=_req_str(fn, ip, "NomeCompletoParlamentar"),
        gender=_req_str(fn, ip, "SexoParlamentar"),
        party=_opt_str(fn, ip, "SiglaPartidoParlamentar"),
        uf=_req_str(fn, ip, "UfParlamentar"),
        photo_url=_opt_str(fn, ip, "UrlFotoParlamentar"),
        page_url=_opt_str(fn, ip, "UrlPaginaParlamentar"),
        email=_opt_str(fn, ip, "EmailParlamentar"),
    )


def _matter_of(fn: str, raw: object) -> Matter:
    m = object_of(fn, raw)
    im = object_of(fn, m.get("IdentificacaoMateria"))
    db_raw = m.get("DadosBasicosMateria")
    db: dict[str, object] = {} if db_raw is None else object_of(fn, db_raw)
    tram = _req_str(fn, im, "IndicadorTramitando")
    if tram == "Sim":
        in_progress = True
    elif tram == "Não":
        in_progress = False
    else:
        raise mismatch(fn)
    return Matter(
        code=_req_str(fn, im, "CodigoMateria"),
        identification=_req_str(fn, im, "DescricaoIdentificacaoMateria"),
        subtype=_req_str(fn, im, "SiglaSubtipoMateria"),
        subtype_description=_req_str(fn, im, "DescricaoSubtipoMateria"),
        number=_req_str(fn, im, "NumeroMateria"),
        year=_req_str(fn, im, "AnoMateria"),
        in_progress=in_progress,
        summary=_opt_str(fn, db, "EmentaMateria"),
        author=_opt_str(fn, db, "Autor"),
        presented_on=_opt_date(fn, db, "DataApresentacao"),
    )


def _get_obj(
    fn: str,
    path: str,
    client_args: tuple[str | None, float, str | None],
    code: object = None,
    *,
    has_code: bool = False,
) -> dict[str, object]:
    base_url, timeout, user_agent = client_args
    client = client_of(fn, _BASE_URL, base_url, timeout, user_agent)
    if has_code:
        id_num = _code_of(fn, code)
        path = path.format(code=id_num)
    reply = get(client, path)
    if reply.status == NOT_FOUND_STATUS:
        raise BrasilInterfaceApiError(
            ApiErrorKind.NOT_FOUND,
            fn,
            f"{fn}: HTTP 404",
            rule="senado.R8",
        )
    return object_of(fn, json_of(reply.text))


def list_senators(
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[Senator]:
    """List senators currently in office (senado.R2, senado.R5)."""
    fn = "senado.listSenators"
    body = _get_obj(fn, "/dadosabertos/senador/lista/atual.json", (base_url, timeout, user_agent))
    root = object_of(fn, body.get("ListaParlamentarEmExercicio"))
    ps = object_of(fn, root.get("Parlamentares"))
    return [_senator_of(fn, item) for item in items_of(fn, ps.get("Parlamentar"))]


def get_senator(
    code: int,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> Senator | None:
    """Look up a senator by numeric code; returns None when absent on HTTP 200 (DEC-511)."""
    fn = "senado.getSenator"
    body = _get_obj(
        fn,
        "/dadosabertos/senador/{code}.json",
        (base_url, timeout, user_agent),
        code,
        has_code=True,
    )
    det = object_of(fn, body.get("DetalheParlamentar"))
    parl = det.get("Parlamentar")
    return None if parl is None else _senator_of(fn, parl)


def get_matter(
    code: int,
    /,
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> Matter | None:
    """Look up a matter by numeric code; returns None when absent on HTTP 200 (DEC-511)."""
    fn = "senado.getMatter"
    body = _get_obj(
        fn,
        "/dadosabertos/materia/{code}.json",
        (base_url, timeout, user_agent),
        code,
        has_code=True,
    )
    det = object_of(fn, body.get("DetalheMateria"))
    mat = det.get("Materia")
    return None if mat is None else _matter_of(fn, mat)
