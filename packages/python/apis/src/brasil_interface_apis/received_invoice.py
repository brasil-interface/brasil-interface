# Copyright 2023-2026 Pietro Bondioli
"""The invoices (NF-e) and events the tax authority keeps for a company (receivedInvoice.R1 to R10).

They come from `NFeDistribuicaoDFe`, which needs the company's own ICP-Brasil certificate.
"""

import re
import ssl
from collections.abc import Callable
from dataclasses import dataclass
from typing import Final
from xml.etree.ElementTree import Element

from brasil_interface_apis._document_numbers import cnpj_of, cpf_of, nfe_key_of
from brasil_interface_apis._post import send_secret
from brasil_interface_apis._received_invoice_document import NFE, document_of, text_at
from brasil_interface_apis._received_invoice_tls import (
    certificates_of,
    context_of,
    private_key_of,
    server_ca_of,
)
from brasil_interface_apis._received_invoice_types import (
    DocumentType,
    EventSummary,
    GetByKeyRequest,
    GetByNsuRequest,
    InvoiceStatus,
    InvoiceSummary,
    ListSinceRequest,
    ReceivedDocument,
    ReceivedInvoicePage,
    ReceivedInvoiceRequest,
)
from brasil_interface_apis._xml import children_of, element_at, root_of
from brasil_interface_apis.errors import (
    ApiErrorKind,
    BrasilInterfaceApiError,
    bad_argument,
    bad_input,
)
from brasil_interface_apis.http import MEBIBYTE, Client, client_of

__all__ = [
    "DocumentType",
    "EventSummary",
    "GetByKeyRequest",
    "GetByNsuRequest",
    "InvoiceStatus",
    "InvoiceSummary",
    "ListSinceRequest",
    "ReceivedDocument",
    "ReceivedInvoicePage",
    "ReceivedInvoiceRequest",
    "get_by_key",
    "get_by_nsu",
    "list_since",
]

_MAX_TAGS: Final = 1000
_ENVIRONMENTS: Final = {
    "production": ("https://www1.nfe.fazenda.gov.br", "1"),
    "test": ("https://hom1.nfe.fazenda.gov.br", "2"),
}
_PATH: Final = "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx"
_FAKE_SERVER: Final = re.compile(r"https://127\.0\.0\.1:[1-9][0-9]{0,4}/")
_SOAP: Final = "http://schemas.xmlsoap.org/soap/envelope/"
_WSDL: Final = "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe"
_HEADERS: Final = {
    "accept": "text/xml",
    "content-type": "text/xml; charset=utf-8",
    # SOAP 1.1, section 6.1.1, wants this header.
    "soapaction": f'"{_WSDL}/nfeDistDFeInteresse"',
}
_STATE: Final = re.compile(r"1[1-7]|2[1-9]|3[1235]|4[123]|5[0123]")
_NSU: Final = re.compile(r"[0-9]{1,15}")
_DIGITS: Final = re.compile(r"[0-9]+")
_STATUS: Final = re.compile(r"[0-9]{3}")
_XML_SPACES: Final = " \t\r\n"
_MODEL: Final = "55"
_PAGE_SIZE: Final = 50
_MAX_REPLY: Final = 16 * MEBIBYTE  # receivedInvoice.R4
_HOUR: Final = 3600
_OK: Final = 200
_AUTH: Final = re.compile(r"28[0-6]|47[23]|593")
_BAD_TAX_ID: Final = ("489", "490")
_BAD_KEY: Final = re.compile(r"236|61[4-9]|632|64[01]|65[34]")
# What a reply has at most once, with cStat and what is around it (receivedInvoice.R6).
_ONCE: Final = ("ultNSU", "maxNSU", "loteDistDFeInt")


@dataclass(frozen=True, slots=True)
class _Options:
    """The client, and the roots of the fake server when it is the one to ask."""

    client: Client
    server_ca: ssl.SSLContext | None


@dataclass(frozen=True, slots=True)
class _Query:
    """One of the three queries: the argument it is about, its check and its element."""

    field: str
    value: object
    check: Callable[[str, str, object], str]
    xml: str


@dataclass(frozen=True, slots=True)
class _Answer:
    """The `retDistDFeInt`, its documents (none for 137 and 217), and the value asked for."""

    element: Element
    documents: tuple[ReceivedDocument, ...]
    asked: str


def _upstream(fn: str, what: str) -> BrasilInterfaceApiError:
    """Return the error for a reply that is no answer (receivedInvoice.R6)."""
    kind = ApiErrorKind.UPSTREAM
    return BrasilInterfaceApiError(kind, fn, f"{fn}: {what}", rule="receivedInvoice.R6")


def _bad_shape(fn: str) -> BrasilInterfaceApiError:
    """Return the error for a reply of another shape."""
    return _upstream(fn, "the reply does not have the expected shape")


def _options_of(
    fn: str,
    base_url: str | None,
    server_ca_pem: str | None,
    timeout: float | None,
    user_agent: str | None,
) -> _Options:
    """Return the options, or raise invalid_argument for an address out of the closed list (R1)."""
    rule = "receivedInvoice.R1"
    # Without base_url the address is the one of the environment, a field, checked after these.
    client = client_of(fn, _ENVIRONMENTS["production"][0], base_url, timeout, user_agent)
    if base_url is not None and _FAKE_SERVER.fullmatch(base_url) is None:
        raise bad_argument(fn, "baseUrl", rule, "baseUrl must be https://127.0.0.1:<port>/")
    if (base_url is None) != (server_ca_pem is None):
        raise bad_argument(fn, "serverCaPem", rule, "baseUrl and serverCaPem go together")
    return _Options(client, None if server_ca_pem is None else server_ca_of(fn, server_ca_pem))


def _require_request(fn: str, request: object, wanted: type[ReceivedInvoiceRequest]) -> None:
    """Raise invalid_argument for what is not the request of this function (receivedInvoice.R3)."""
    if not isinstance(request, wanted):
        what = f"request must be a {wanted.__name__}"
        raise bad_argument(fn, "request", "receivedInvoice.R3", what)


def _environment_of(fn: str, environment: object) -> tuple[str, str]:
    """Return the address and the code of an environment (receivedInvoice.R1)."""
    name = "production" if environment is None else environment
    if not isinstance(name, str) or name not in _ENVIRONMENTS:
        what = "environment must be production or test"
        raise bad_argument(fn, "environment", "receivedInvoice.R1", what)
    return _ENVIRONMENTS[name]


def _tax_id_xml(fn: str, tax_id: object) -> str:
    """Return the CNPJ or CPF element (receivedInvoice.R3)."""
    cnpj, cpf = cnpj_of(tax_id), cpf_of(tax_id)
    # The check digits of an all-zero CNPJ are right, but no company has it.
    if cnpj is not None and cnpj.strip("0"):
        return f"<CNPJ>{cnpj}</CNPJ>"
    if cpf is None:
        raise bad_input(fn, "taxId", "receivedInvoice.R3", "taxId is not a valid CNPJ or CPF")
    return f"<CPF>{cpf}</CPF>"


def _state_xml(fn: str, state_code: object) -> str:
    """Return the cUFAutor element, or nothing without a state (receivedInvoice.R3)."""
    if state_code is None:
        return ""
    if not isinstance(state_code, str) or _STATE.fullmatch(state_code) is None:
        what = "stateCode must be the IBGE code of a state"
        raise bad_argument(fn, "stateCode", "receivedInvoice.R3", what)
    return f"<cUFAutor>{state_code}</cUFAutor>"


def _nsu_of(fn: str, field: str, value: object) -> str:
    """Return an NSU with its 15 digits (receivedInvoice.R3)."""
    if not isinstance(value, str) or _NSU.fullmatch(value) is None:
        what = f"{field} must be text of 1 to 15 digits"
        raise bad_argument(fn, field, "receivedInvoice.R3", what)
    return value.zfill(15)


def _asked_key_of(fn: str, field: str, value: object) -> str:
    """Return an NF-e key of model 55 (receivedInvoice.R3)."""
    key = nfe_key_of(value)
    if key is None or key[20:22] != _MODEL:
        raise bad_input(fn, field, "receivedInvoice.R3", "key is not a valid key of model 55")
    return key


def _ask(fn: str, options: _Options, request: ReceivedInvoiceRequest, query: _Query) -> _Answer:
    """Check the fields in their order, send one query and read the reply (R3, R4, R6)."""
    certificates = certificates_of(fn, request.certificate_pem)
    key = private_key_of(fn, request.private_key_pem)
    company = _tax_id_xml(fn, request.tax_id)
    asked = query.check(fn, query.field, query.value)
    root, code = _environment_of(fn, request.environment)
    state = _state_xml(fn, request.state_code)
    # It needs two fields, so it comes after all of them (C-SIG-12).
    context = context_of(fn, certificates, key, options.server_ca)
    given = options.client
    base_url = root if options.server_ca is None else given.base_url
    client = Client(fn, base_url, given.timeout, given.user_agent)
    # Every value here has passed a pattern of digits and capital letters: none needs an escape.
    body = (
        f'<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="{_SOAP}"><soap:Body>'
        f'<nfeDistDFeInteresse xmlns="{_WSDL}"><nfeDadosMsg>'
        f'<distDFeInt xmlns="{NFE}" versao="1.01"><tpAmb>{code}</tpAmb>{state}{company}'
        f"{query.xml.format(asked)}</distDFeInt></nfeDadosMsg></nfeDistDFeInteresse>"
        "</soap:Body></soap:Envelope>"
    )
    reply = send_secret(client, _PATH, body, _HEADERS, _MAX_REPLY, context)
    if reply.status != _OK:
        raise _upstream(fn, f"HTTP {reply.status}")
    element, documents = _read(fn, query.field, reply.text)
    return _Answer(element, documents, asked)


def _read(fn: str, field: str, text: str) -> tuple[Element, tuple[ReceivedDocument, ...]]:
    """Return the answer in a SOAP reply and its documents, or raise its error (R5, R6)."""
    root = root_of(text, _MAX_TAGS)
    if root is None or root.tag != f"{_SOAP} Envelope":
        raise _bad_shape(fn)
    body = element_at(root, _SOAP, "Body")
    result = element_at(body, _WSDL, "nfeDistDFeInteresseResponse", "nfeDistDFeInteresseResult")
    answer = element_at(result, NFE, "retDistDFeInt")
    status = text_at(answer, "cStat") or ""
    if answer is None or _STATUS.fullmatch(status) is None:
        raise _bad_shape(fn)
    # A 656 counts whatever else is wrong: the caller must wait.
    if status != "656" and any(len(children_of(answer, NFE, name)) > 1 for name in _ONCE):
        raise _bad_shape(fn)
    # A list has no "none", and it sends no key, so a 217 there is no answer to it.
    if status == "137" or (status == "217" and field != "afterNsu"):
        return answer, ()
    if status != "138":
        # A caller who lost the position starts again from the one of a 656 (NT, 3.11.4.1).
        listed = status == "656" and field == "afterNsu"
        raise _refusal(fn, field, status, _position_at(answer, "ultNSU") if listed else "")
    batch = element_at(answer, NFE, "loteDistDFeInt")
    zipped = [] if batch is None else children_of(batch, NFE, "docZip")
    if not 1 <= len(zipped) <= (_PAGE_SIZE if field == "afterNsu" else 1):
        raise _bad_shape(fn)
    return answer, tuple(map(document_of, zipped))


def _refusal(fn: str, field: str, status: str, last: str) -> BrasilInterfaceApiError:
    """Return the error of a cStat, in our own words: the server's may quote the request (R6)."""
    rule = "receivedInvoice.R6"
    code = f"cStat {status}"
    if status == "656":
        known = f"; the last NSU is {last}" if _NSU.fullmatch(last) else ""
        what = f"{fn}: {code}: too many queries, wait one hour{known}"
        kind = ApiErrorKind.RATE_LIMITED
        return BrasilInterfaceApiError(kind, fn, what, rule=rule, retry_after=_HOUR)
    if _AUTH.fullmatch(status):
        what = f"{fn}: {code}: the certificate was refused"
        return BrasilInterfaceApiError(ApiErrorKind.AUTH, fn, what, rule=rule)
    if status in _BAD_TAX_ID:
        return bad_input(fn, "taxId", rule, f"{code}: the taxId was refused")
    # A code about an argument that the function does not have is no answer to it.
    if status == "589" and field != "key":
        return bad_input(fn, field, rule, f"{code}: the NSU is over the last one")
    if _BAD_KEY.fullmatch(status) and field == "key":
        return bad_input(fn, field, rule, f"{code}: no invoice is given for this key")
    return _upstream(fn, f"{code}: the query was refused")


def _position_at(answer: Element, name: str) -> str:
    """Return the text of an NSU, without the XML spaces around it (receivedInvoice.R6)."""
    return (text_at(answer, name) or "").strip(_XML_SPACES)


def _reply_nsu(fn: str, answer: Element, name: str) -> str:
    """Return an NSU of the reply, or raise upstream."""
    nsu = _position_at(answer, name)
    if _NSU.fullmatch(nsu) is None:
        raise _bad_shape(fn)
    return nsu


def _same_number(nsu: str, asked: str) -> bool:
    """Compare two NSU as numbers. int() refuses a text of over 4300 digits."""
    return _DIGITS.fullmatch(nsu) is not None and nsu.lstrip("0") == asked.lstrip("0")


def list_since(
    request: ListSinceRequest,
    /,
    *,
    base_url: str | None = None,
    server_ca_pem: str | None = None,
    timeout: float | None = None,
    user_agent: str | None = None,
) -> ReceivedInvoicePage:
    """Return the next documents after an NSU, at most 50.

    Keep `last_nsu` and send it as the next `after_nsu`. When `has_more` is False, wait one hour:
    a call before that, or out of order, blocks the CNPJ for one hour, and each call during the
    block starts the hour again. After 60 days without a call for a CPF or a base CNPJ (its first
    8 characters) the service stops giving it NSU, and what comes until the next call never gets
    one (receivedInvoice.R7).

    `base_url` is only for a fake server, `https://127.0.0.1:<port>/`, and needs `server_ca_pem`,
    the only root trusted for it.
    """
    fn = "receivedInvoice.listSince"
    options = _options_of(fn, base_url, server_ca_pem, timeout, user_agent)
    _require_request(fn, request, ListSinceRequest)
    after = "0" if request.after_nsu is None else request.after_nsu
    query = _Query("afterNsu", after, _nsu_of, "<distNSU><ultNSU>{}</ultNSU></distNSU>")
    answer = _ask(fn, options, request, query)
    last_nsu = _reply_nsu(fn, answer.element, "ultNSU")
    max_nsu = _reply_nsu(fn, answer.element, "maxNSU")
    # Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
    has_more = bool(answer.documents) and int(last_nsu) < int(max_nsu)
    return ReceivedInvoicePage(answer.documents, last_nsu, max_nsu, has_more)


def get_by_nsu(
    request: GetByNsuRequest,
    /,
    *,
    base_url: str | None = None,
    server_ca_pem: str | None = None,
    timeout: float | None = None,
    user_agent: str | None = None,
) -> ReceivedDocument | None:
    """Return the document of one NSU, or None. The options are the ones of `list_since`.

    The service allows 20 calls an hour: count the ones of `get_by_nsu` and `get_by_key` together
    (receivedInvoice.R7).
    """
    fn = "receivedInvoice.getByNsu"
    options = _options_of(fn, base_url, server_ca_pem, timeout, user_agent)
    _require_request(fn, request, GetByNsuRequest)
    query = _Query("nsu", request.nsu, _nsu_of, "<consNSU><NSU>{}</NSU></consNSU>")
    answer = _ask(fn, options, request, query)
    for document in answer.documents:
        if document.nsu is not None and not _same_number(document.nsu, answer.asked):
            raise _bad_shape(fn)
    return next(iter(answer.documents), None)


def get_by_key(
    request: GetByKeyRequest,
    /,
    *,
    base_url: str | None = None,
    server_ca_pem: str | None = None,
    timeout: float | None = None,
    user_agent: str | None = None,
) -> ReceivedDocument | None:
    """Return the invoice of one key, or None. The options are the ones of `list_since`.

    The service allows 20 calls an hour: count the ones of `get_by_nsu` and `get_by_key` together
    (receivedInvoice.R7).
    """
    fn = "receivedInvoice.getByKey"
    options = _options_of(fn, base_url, server_ca_pem, timeout, user_agent)
    _require_request(fn, request, GetByKeyRequest)
    query = _Query("key", request.key, _asked_key_of, "<consChNFe><chNFe>{}</chNFe></consChNFe>")
    answer = _ask(fn, options, request, query)
    for document in answer.documents:
        if document.key is not None and document.key != answer.asked:
            raise _bad_shape(fn)
    return next(iter(answer.documents), None)
