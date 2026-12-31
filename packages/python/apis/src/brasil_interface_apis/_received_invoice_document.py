# Copyright 2023-2026 Pietro Bondioli
"""The documents of a reply of `received_invoice` (receivedInvoice.R5, R8, R9)."""

import base64
import re
import zlib
from typing import Final
from xml.etree.ElementTree import Element

from brasil_interface_apis._received_invoice_types import (
    DocumentType,
    EventSummary,
    InvoiceStatus,
    InvoiceSummary,
    ReceivedDocument,
)
from brasil_interface_apis._xml import children_of, element_at, root_of, text_of
from brasil_interface_apis.http import MEBIBYTE

NFE: Final = "http://www.portalfiscal.inf.br/nfe"
"""The namespace of the reply and of every document."""
_MAX_DOCUMENT: Final = MEBIBYTE  # after gzip (receivedInvoice.R4)
_MAX_TAGS: Final = 150_000
_GZIP: Final = 16 + zlib.MAX_WBITS
_CHUNK: Final = 4096
_XML_SPACES: Final = re.compile(r"[ \t\r\n]+")
_BASE64: Final = re.compile(r"[A-Za-z0-9+/]*={0,2}")
_KEY: Final = re.compile(r"[0-9]{6}[0-9A-Z]{12}[0-9]{26}")
_KEY_ID: Final = "NFe"
# The cStat of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3.
_PROTOCOL_STATUS: Final[dict[str | None, InvoiceStatus]] = {
    "100": "authorized",
    "150": "authorized",
    "101": "cancelled",
    "151": "cancelled",
    "110": "denied",
    "301": "denied",
    "302": "denied",
    "303": "denied",
}
# The cSitNFe of a summary: NT 2014.002, 3.11.1.
_SUMMARY_STATUS: Final[dict[str | None, InvoiceStatus]] = {
    "1": "authorized",
    "2": "denied",
    "3": "cancelled",
}

type _Content = tuple[DocumentType, str | None, InvoiceSummary | None, EventSummary | None]


def text_at(start: Element | None, *path: str) -> str | None:
    """Return the text at a path of NF-e elements, or None when absent, empty or there twice."""
    element = element_at(start, NFE, *path)
    return None if element is None else text_of(element) or None


def _key_of(text: str | None) -> str | None:
    """Return a key, or None for a text of another shape (receivedInvoice.R8)."""
    return text if text is not None and _KEY.fullmatch(text) else None


def _tax_id_at(start: Element | None) -> str | None:
    """Return the CNPJ or the CPF. A layout has one of them, so both is a field there twice."""
    if start is None:
        return None
    names = [name for name in ("CNPJ", "CPF") if children_of(start, NFE, name)]
    return text_at(start, names[0]) if len(names) == 1 else None


def _invoice_of(status: InvoiceStatus | None, *fields: str | None) -> InvoiceSummary | None:
    """Return the fields of an invoice, or None when one has no value (receivedInvoice.R9)."""
    match fields:
        case (str(tax_id), str(name), str(issued_at), str(total)):
            return InvoiceSummary(tax_id, name, issued_at, total, status)
        case _:
            return None


def _event_of(*fields: str | None) -> EventSummary | None:
    """Return the fields of an event, or None when one has no value (receivedInvoice.R9)."""
    match fields:
        case (str(code), str(sequence), str(description), str(occurred_at), str(protocol)):
            return EventSummary(code, sequence, description, occurred_at, protocol)
        case _:
            return None


def _read_invoice(root: Element) -> _Content:
    """Read an `nfeProc`."""
    info = element_at(root, NFE, "NFe", "infNFe")
    issuer = element_at(info, NFE, "emit")
    own_id = "" if info is None else info.get("Id", "")
    invoice = _invoice_of(
        _PROTOCOL_STATUS.get(text_at(root, "protNFe", "infProt", "cStat")),
        _tax_id_at(issuer),
        text_at(issuer, "xNome"),
        text_at(info, "ide", "dhEmi"),
        text_at(info, "total", "ICMSTot", "vNF"),
    )
    key = own_id.removeprefix(_KEY_ID) if own_id.startswith(_KEY_ID) else None
    return "invoice", _key_of(key), invoice, None


def _read_invoice_summary(root: Element) -> _Content:
    """Read a `resNFe`."""
    invoice = _invoice_of(
        _SUMMARY_STATUS.get(text_at(root, "cSitNFe")),
        _tax_id_at(root),
        text_at(root, "xNome"),
        text_at(root, "dhEmi"),
        text_at(root, "vNF"),
    )
    return "invoiceSummary", _key_of(text_at(root, "chNFe")), invoice, None


def _read_event(root: Element) -> _Content:
    """Read a `procEventoNFe`."""
    info = element_at(root, NFE, "evento", "infEvento")
    event = _event_of(
        text_at(info, "tpEvento"),
        text_at(info, "nSeqEvento"),
        text_at(info, "detEvento", "descEvento"),
        text_at(info, "dhEvento"),
        # The protocol of the event itself: detEvento may have the one of the invoice.
        text_at(root, "retEvento", "infEvento", "nProt"),
    )
    return "event", _key_of(text_at(info, "chNFe")), None, event


def _read_event_summary(root: Element) -> _Content:
    """Read a `resEvento`."""
    event = _event_of(
        text_at(root, "tpEvento"),
        text_at(root, "nSeqEvento"),
        text_at(root, "xEvento"),
        text_at(root, "dhEvento"),
        text_at(root, "nProt"),
    )
    return "eventSummary", _key_of(text_at(root, "chNFe")), None, event


_READERS: Final = {
    f"{NFE} nfeProc": _read_invoice,
    f"{NFE} resNFe": _read_invoice_summary,
    f"{NFE} procEventoNFe": _read_event,
    f"{NFE} resEvento": _read_event_summary,
}


def _gunzip(packed: bytes) -> bytes:
    """Return the text of a gzip of one or more members, or raise ValueError or zlib.error.

    It stops at the limit, before a gzip bomb fills the memory. The gzip module is not used: it
    skips zeros after the end, which are bad gzip here (receivedInvoice.R8).
    """
    text = bytearray()
    member = zlib.decompressobj(_GZIP)
    at = 0
    while at < len(packed) or not member.eof:
        if member.eof:
            member = zlib.decompressobj(_GZIP)
        chunk = packed[at : at + _CHUNK]
        text += member.decompress(chunk, _MAX_DOCUMENT + 1 - len(text))
        if not chunk or len(text) > _MAX_DOCUMENT:
            msg = "cut short, or over the limit"
            raise ValueError(msg)
        at += len(chunk) - len(member.unused_data)
    return bytes(text)


def _unzipped(content: str | None) -> str | None:
    """Return the text of a docZip, or None for bad base64, gzip or UTF-8, or one too long."""
    text = _XML_SPACES.sub("", content or "")
    if len(text) % 4 or _BASE64.fullmatch(text) is None:
        return None
    try:
        return _gunzip(base64.b64decode(text)).decode()
    except (ValueError, zlib.error):
        return None


def document_of(zipped: Element) -> ReceivedDocument:
    """Return the document of a docZip. One that cannot be read is `unreadable`, with no error."""
    xml = _unzipped(text_of(zipped))
    root = None if xml is None else root_of(xml, _MAX_TAGS)
    content: _Content = "unreadable", None, None, None
    if root is not None:
        read = _READERS.get(root.tag)
        content = ("other", None, None, None) if read is None else read(root)
    kind, key, invoice, event = content
    return ReceivedDocument(
        nsu=zipped.get("NSU"),
        schema=zipped.get("schema"),
        type=kind,
        xml=xml,
        key=key,
        invoice=invoice,
        event=event,
    )
