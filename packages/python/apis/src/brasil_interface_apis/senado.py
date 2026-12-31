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
    photo: str | None
    page: str | None
    email: str | None


@dataclass(frozen=True, slots=True)
class Matter:
    """Identification and basic details of a legislative matter (senado.R7)."""

    id: int
    code: int
    identification: str
    in_progress: bool
    document_type: str | None
    summary: str | None
    author: str | None
    presented_on: str | None
    current_status: str | None
    document: str | None


def _code_of(fn: str, value: object) -> int:
    """Validate a Senado numeric code (senado.R1, DEC-512)."""
    if type(value) is not int or value < 1 or value > MAX_SAFE_INTEGER:
        raise bad_argument(fn, "code", "senado.R1", "code must be an integer from 1 to 2^53 - 1")
    return value


def _req_int(fn: str, obj: dict[str, object], key: str) -> int:
    value = obj.get(key)
    if type(value) is not int or value < 1 or value > MAX_SAFE_INTEGER:
        raise mismatch(fn)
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
        photo=_opt_str(fn, ip, "UrlFotoParlamentar"),
        page=_opt_str(fn, ip, "UrlPaginaParlamentar"),
        email=_opt_str(fn, ip, "EmailParlamentar"),
    )


def _matter_of(fn: str, raw: object) -> Matter:
    m = object_of(fn, raw)
    tram = _req_str(fn, m, "tramitando")
    if tram == "Sim":
        in_progress = True
    elif tram == "Não":
        in_progress = False
    else:
        raise mismatch(fn)
    return Matter(
        id=_req_int(fn, m, "id"),
        code=_req_int(fn, m, "codigoMateria"),
        identification=_req_str(fn, m, "identificacao"),
        in_progress=in_progress,
        document_type=_opt_str(fn, m, "tipoDocumento"),
        summary=_opt_str(fn, m, "ementa"),
        author=_opt_str(fn, m, "autoria"),
        presented_on=_opt_date(fn, m, "dataApresentacao"),
        current_status=_opt_str(fn, m, "situacaoAtual"),
        document=_opt_str(fn, m, "urlDocumento"),
    )


def _get_json(
    fn: str,
    path: str,
    client_args: tuple[str | None, float, str | None],
    code: object = None,
    *,
    has_code: bool = False,
) -> object:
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
    return json_of(reply.text)


def list_senators(
    *,
    base_url: str | None = None,
    timeout: float = 10,
    user_agent: str | None = None,
) -> list[Senator]:
    """List senators currently in office (senado.R2, senado.R5)."""
    fn = "senado.listSenators"
    body = object_of(
        fn,
        _get_json(fn, "/dadosabertos/senador/lista/atual.json", (base_url, timeout, user_agent)),
    )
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
    body = object_of(
        fn,
        _get_json(
            fn,
            "/dadosabertos/senador/{code}.json",
            (base_url, timeout, user_agent),
            code,
            has_code=True,
        ),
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
    """Look up a matter by numeric code; returns None on [] and upstream on >1 row (DEC-511)."""
    fn = "senado.getMatter"
    rows = items_of(
        fn,
        _get_json(
            fn,
            "/dadosabertos/processo?codigoMateria={code}",
            (base_url, timeout, user_agent),
            code,
            has_code=True,
        ),
    )
    if not rows:
        return None
    if len(rows) > 1:
        raise mismatch(fn)
    return _matter_of(fn, rows[0])
