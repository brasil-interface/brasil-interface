# Copyright 2023-2026 Pietro Bondioli
"""Pix charges: the JSON body of a charge and the last day to pay it (pixCharge.R1 to R19)."""

import json
from dataclasses import replace

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, pix_charge
from brasil_interface.pix_charge import DueChargeInput, ImmediateChargeInput

CHARGE = DueChargeInput(
    receiver="cobranca@example.com",
    amount="37.00",
    due_date="2026-07-31",
    payer_tax_id="11222333000181",
    payer_name="Empresa de Alimentos SA",
)


def test_an_immediate_charge_is_json_that_reads_back() -> None:
    """The immediate body reads back as the request, with one day to pay by default (R3, R8)."""
    payer_name = 'Ana "Naná" \\ Souza'
    fields = ImmediateChargeInput(
        receiver=CHARGE.receiver,
        amount=CHARGE.amount,
        payer_tax_id=CHARGE.payer_tax_id,
        payer_name=payer_name,
    )
    assert json.loads(pix_charge.build_immediate(fields)) == {
        "calendario": {"expiracao": 86_400},
        "devedor": {"cnpj": "11222333000181", "nome": payer_name},
        "valor": {"original": "37.00"},
        "chave": CHARGE.receiver,
    }


def test_a_charge_with_a_due_date_is_json_that_reads_back() -> None:
    """The due-date body carries the fine, the interest and the discount (R12, R13, R15)."""
    body = pix_charge.build_due(
        replace(
            CHARGE,
            fine_type="2",
            fine_value="2",
            interest_type="3",
            interest_value="1",
            discount_type="1",
            discount_value="5.5",
            discount_date="2026-07-20",
        ),
    )
    assert json.loads(body)["valor"] == {
        "original": "37.00",
        "multa": {"modalidade": 2, "valorPerc": "2.00"},
        "juros": {"modalidade": 3, "valorPerc": "1.00"},
        "desconto": {
            "modalidade": 1,
            "descontoDataFixa": [{"data": "2026-07-20", "valorPerc": "5.50"}],
        },
    }


def test_an_error_names_the_field_and_the_rule() -> None:
    """The error carries the function, the field and the rule of the first wrong field (R15)."""
    with pytest.raises(BrasilInterfaceError) as caught:
        pix_charge.build_due(replace(CHARGE, discount_date="2026-07-20"))
    error = caught.value
    assert error.kind is ErrorKind.INVALID_ARGUMENT
    assert (error.function, error.field, error.rule) == (
        "pixCharge.buildDue",
        "discountDate",
        "pixCharge.R15",
    )


def test_the_closed_days_are_not_changed() -> None:
    """A list or a tuple of closed days is read, and the caller keeps it as it was (R17)."""
    closed = ["2026-08-03", "2026-07-31"]
    assert pix_charge.get_last_payment_date("2026-07-31", 0, closed) == "2026-08-04"
    assert closed == ["2026-08-03", "2026-07-31"]
    assert pix_charge.get_last_payment_date("2026-07-31", 0, ("2026-08-03", "2026-07-31")) == (
        "2026-08-04"
    )
