# Copyright 2023-2026 Pietro Bondioli
"""Received Pix: the refund body and the notices (pixPayment.R1 to R8)."""

import json

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, pix_charge, pix_payment
from brasil_interface.pix_payment import RefundInput

PIX = {
    "endToEndId": "E12345678202009091221abcdef12345",
    "valor": "110.00",
    "horario": "2020-09-09T20:15:00.358Z",
}
RETURN_ID = "D12345678202009091221abcdf098765"
REFUND = {
    "id": "1",
    "rtrId": RETURN_ID,
    "valor": "10.00",
    "horario": {"solicitacao": PIX["horario"]},
    "status": "EM_PROCESSAMENTO",
}


def test_a_refund_is_json_that_reads_back() -> None:
    """The refund body reads back, with the amount in two places (R1, R2, R4)."""
    description = 'Troco "devolvido" \\'
    body = pix_payment.build_refund(RefundInput(amount="7.9", description=description))
    assert json.loads(body) == {"valor": "7.90", "descricao": description}


@pytest.mark.parametrize("description", ["a\ud800", "\udc00b"])
def test_half_of_a_surrogate_pair_is_not_text(description: str) -> None:
    """UTF-8 cannot carry it, so the body could not be sent (R1)."""
    with pytest.raises(BrasilInterfaceError) as caught:
        pix_payment.build_refund(RefundInput(amount="1.00", description=description))
    assert (caught.value.kind, caught.value.rule) == (ErrorKind.INVALID_ARGUMENT, "pixPayment.R1")


def test_a_payment_and_its_refunds_come_from_the_same_body() -> None:
    """The payments and the refunds of one body are read in order (R6, R7)."""
    body = json.dumps({"pix": [PIX, {**PIX, "devolucoes": [REFUND]}]})
    assert [pix.amount for pix in pix_payment.get_payments(body)] == ["110.00", "110.00"]
    assert pix_payment.get_refunds(body) == [
        pix_payment.PixRefundInfo(
            end_to_end_id=PIX["endToEndId"],
            refund_id="1",
            return_id=RETURN_ID,
            amount="10.00",
            status="EM_PROCESSAMENTO",
            nature="ORIGINAL",
            requested_at=PIX["horario"],
            settled_at=None,
            reason=None,
        ),
    ]


def test_a_body_has_up_to_a_million_code_points() -> None:
    """The cap counts the raw text in code points, before the body is parsed (R5)."""
    start = '{"pix":[],"x":"'
    body = start + "\U0001f600" * (1_000_000 - len(start) - 2) + '"}'
    assert pix_payment.get_payments(body) == []
    with pytest.raises(BrasilInterfaceError) as caught:
        pix_payment.get_payments(f"{body} ")
    assert (caught.value.kind, caught.value.rule) == (ErrorKind.INVALID_INPUT, "pixPayment.R5")


def test_the_body_of_a_charge_that_was_built_is_not_a_notification() -> None:
    """A body that was built for a charge has no `pix` list, so it is invalid input (R6)."""
    body = pix_charge.build_immediate(
        pix_charge.ImmediateChargeInput(receiver="cobranca@example.com", amount="1.00"),
    )
    with pytest.raises(BrasilInterfaceError) as caught:
        pix_payment.get_payments(body)
    assert (caught.value.kind, caught.value.rule) == (ErrorKind.INVALID_INPUT, "pixPayment.R6")
