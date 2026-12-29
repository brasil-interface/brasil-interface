# Copyright 2023-2026 Pietro Bondioli
"""Received Pix: the refund request and the notices the PSP sends (pixPayment.R1 to R8)."""

from dataclasses import dataclass

from brasil_interface._pix_body import BodyReader
from brasil_interface._pix_fields import FieldReader, money

__all__ = [
    "PixChargeNotice",
    "PixPaymentInfo",
    "PixRefundInfo",
    "RefundInput",
    "build_refund",
    "get_charges",
    "get_payments",
    "get_refunds",
]


@dataclass(frozen=True, slots=True)
class RefundInput:
    """The fields `build_refund` takes, all text. An absent optional field is None."""

    # The amount in reais to give back, such as `7.89` (R2).
    amount: str
    # `ORIGINAL` or `RETIRADA` (R3). Without it, the PSP takes `ORIGINAL`.
    nature: str | None = None
    # The text shown to the payer, up to 140 characters (R4).
    description: str | None = None


@dataclass(frozen=True, slots=True)
class PixPaymentInfo:
    """A received Pix."""

    # The end-to-end id, unique for each Pix.
    end_to_end_id: str
    # The amount in reais, such as `110.00`.
    amount: str
    # When it was paid, as the PSP writes it.
    paid_at: str
    # The txid of the charge it pays, if any.
    txid: str | None
    # The Pix key that received.
    receiver: str | None
    # The text the payer wrote.
    message: str | None


@dataclass(frozen=True, slots=True)
class PixRefundInfo:
    """A refund of a received Pix."""

    # The end-to-end id of the Pix.
    end_to_end_id: str
    # The id the receiver gave the refund.
    refund_id: str
    # The id of the refund in the Pix system (`rtrId`).
    return_id: str
    amount: str
    # `EM_PROCESSAMENTO`, `DEVOLVIDO`, `NAO_REALIZADO`, or a status the API adds later.
    status: str
    nature: str
    requested_at: str | None
    settled_at: str | None
    # Why it was refused, if it was.
    reason: str | None


@dataclass(frozen=True, slots=True)
class PixChargeNotice:
    """A charge that changed."""

    # `immediate` or `due`.
    type: str
    txid: str
    # `ATIVA`, `CONCLUIDA` and others, as the PSP writes it.
    status: str
    amount: str | None
    # The Pix code to copy and paste.
    pix_code: str | None


def build_refund(fields: RefundInput) -> str:
    """Return the JSON body that asks for a refund, for `PUT /pix/{e2eid}/devolucao/{id}` (R1).

    Nothing is sent: the caller's HTTP client sends it. Raises invalid_argument for the first field
    that is wrong, in declaration order.
    """
    read = FieldReader("pixPayment.buildRefund", "pixPayment.R1", fields)
    value = read.cents("amount", "pixPayment.R2", read.required("amount"))
    body = f'{{"valor":{money(value)}'
    nature = read.optional("nature")
    if nature is not None:
        kind = read.choice("nature", "pixPayment.R3", ("ORIGINAL", "RETIRADA"), nature)
        body += f',"natureza":"{kind}"'
    description = read.optional("description")
    if description is not None:
        body += f',"descricao":{read.text("description", "pixPayment.R4", 140, description)}'
    return f"{body}}}"


def get_payments(body: str) -> list[PixPaymentInfo]:
    """Return the payments of a notification, in order (R6).

    A notification does not prove the payment: confirm the sender, or ask the PSP for the Pix
    before you deliver. Raises invalid_input for a body that is not the JSON of a Pix notification.
    """
    read = BodyReader("pixPayment.getPayments", "pixPayment.R5")
    items = read.items(read.parse(body), "pix", "pixPayment.R6")
    if items is None:
        read.fail("pix", "pixPayment.R6")
    return [
        PixPaymentInfo(
            end_to_end_id=read.text(pix, "endToEndId"),
            amount=read.amount(pix, "valor"),
            paid_at=read.text(pix, "horario"),
            txid=read.optional(pix, "txid"),
            receiver=read.optional(pix, "chave"),
            message=read.optional(pix, "infoPagador"),
        )
        for pix in items
    ]


def get_refunds(body: str) -> list[PixRefundInfo]:
    """Return the refunds of every payment of a notification, in order (R7).

    A notification does not prove the refund: confirm it as `get_payments` says. The errors are
    those of `get_payments`.
    """
    read = BodyReader("pixPayment.getRefunds", "pixPayment.R5")
    items = read.items(read.parse(body), "pix", "pixPayment.R7")
    if items is None:
        read.fail("pix", "pixPayment.R7")
    refunds: list[PixRefundInfo] = []
    for pix in items:
        end_to_end_id = read.text(pix, "endToEndId")
        for refund in read.items(pix, "devolucoes", "pixPayment.R5") or []:
            times = read.as_node(refund.get("horario"), "horario")
            refunds.append(
                PixRefundInfo(
                    end_to_end_id=end_to_end_id,
                    refund_id=read.text(refund, "id"),
                    return_id=read.text(refund, "rtrId"),
                    amount=read.amount(refund, "valor"),
                    status=read.text(refund, "status"),
                    nature=read.optional(refund, "natureza") or "ORIGINAL",
                    requested_at=read.optional(times, "solicitacao"),
                    settled_at=read.optional(times, "liquidacao"),
                    reason=read.optional(refund, "motivo"),
                ),
            )
    return refunds


def get_charges(body: str) -> list[PixChargeNotice]:
    """Return the charges of a charge notification: the immediate ones, then the due ones (R8).

    A notification does not prove the payment, as `get_payments` says. The errors are those of
    `get_payments`.
    """
    read = BodyReader("pixPayment.getCharges", "pixPayment.R5")
    node = read.parse(body)
    immediate = read.items(node, "cobs", "pixPayment.R8")
    due = read.items(node, "cobsv", "pixPayment.R8")
    if immediate is None and due is None:
        read.fail("cobs", "pixPayment.R8")
    return [
        PixChargeNotice(
            type=kind,
            txid=read.text(charge, "txid"),
            status=read.text(charge, "status"),
            amount=read.optional_amount(read.child(charge, "valor"), "original"),
            pix_code=read.optional(charge, "pixCopiaECola"),
        )
        for kind, charges in (("immediate", immediate or []), ("due", due or []))
        for charge in charges
    ]
