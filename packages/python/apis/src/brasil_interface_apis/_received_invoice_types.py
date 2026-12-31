# Copyright 2023-2026 Pietro Bondioli
"""What the functions of `received_invoice` take and give."""

from dataclasses import dataclass, field
from typing import Literal


@dataclass(frozen=True, slots=True, kw_only=True)
class ReceivedInvoiceRequest:
    """What every function needs. Its repr hides the key, the certificate and the taxpayer."""

    certificate_pem: str = field(repr=False)
    """The certificate of the company or person in PEM, then any others of its chain."""
    private_key_pem: str = field(repr=False)
    """The key of the certificate in PEM, not encrypted. Keep it as you keep a password."""
    tax_id: str = field(repr=False)
    """The CNPJ, letters included, or the CPF to read for, with or without its mask."""
    environment: Literal["production", "test"] | None = "production"
    state_code: str | None = None
    """The IBGE code of a state, e.g. `35`."""


@dataclass(frozen=True, slots=True, kw_only=True)
class ListSinceRequest(ReceivedInvoiceRequest):
    """What `list_since` needs."""

    after_nsu: str | None = "0"
    """The `last_nsu` of the page before."""


@dataclass(frozen=True, slots=True, kw_only=True)
class GetByNsuRequest(ReceivedInvoiceRequest):
    """What `get_by_nsu` needs."""

    nsu: str


@dataclass(frozen=True, slots=True, kw_only=True)
class GetByKeyRequest(ReceivedInvoiceRequest):
    """What `get_by_key` needs."""

    key: str
    """An NF-e key, of model 55."""


type InvoiceStatus = Literal["authorized", "denied", "cancelled"]
type DocumentType = Literal[
    "invoice",
    "invoiceSummary",
    "event",
    "eventSummary",
    "other",
    "unreadable",
]


@dataclass(frozen=True, slots=True)
class InvoiceSummary:
    """The main fields of an invoice, as sent."""

    issuer_tax_id: str
    issuer_name: str
    issued_at: str
    total: str
    status: InvoiceStatus | None
    """None when the document does not say one of the three."""


@dataclass(frozen=True, slots=True)
class EventSummary:
    """The main fields of an event, as sent."""

    code: str
    sequence: str
    description: str
    occurred_at: str
    protocol: str


@dataclass(frozen=True, slots=True)
class ReceivedDocument:
    """One document. Its XML signature is not checked (receivedInvoice.R9)."""

    nsu: str | None
    schema: str | None
    """The schema the service names, e.g. `resNFe_v1.01.xsd`."""
    type: DocumentType
    """`unreadable` is one that could not be read. Its NSU still counts."""
    xml: str | None
    """The text as sent, to store. None for bad base64, gzip or UTF-8, or a text over 1 MiB."""
    key: str | None
    """The NF-e key, or None when the document has none of the right shape."""
    invoice: InvoiceSummary | None
    """None when a field of it, `status` apart, is absent, empty or comes twice."""
    event: EventSummary | None
    """None when a field of it is absent, empty or comes twice."""


@dataclass(frozen=True, slots=True)
class ReceivedInvoicePage:
    """The answer of `list_since` (receivedInvoice.R7)."""

    documents: tuple[ReceivedDocument, ...]
    """At most 50, in the order sent."""
    last_nsu: str
    """Keep it, and send it as the next `after_nsu`."""
    max_nsu: str
    has_more: bool
    """When False, wait one hour before the next call: an earlier one blocks the CNPJ."""
