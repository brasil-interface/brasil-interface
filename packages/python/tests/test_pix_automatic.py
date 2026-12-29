# Copyright 2023-2026 Pietro Bondioli
"""Pix Automatico: recurrence ids, bodies and notices (pixAutomatic.R1 to R16)."""

import json

from brasil_interface import pix_automatic
from brasil_interface.pix_automatic import (
    ConfirmationInput,
    RecurrenceInput,
    RecurringChargeInput,
)

ID = "RR1234567820240115abcdefghijk"


def test_a_recurrence_is_json_that_reads_back() -> None:
    """A recurrence with a minimum amount reads back, with a masked CPF (R3, R4, R7)."""
    body = pix_automatic.build_recurrence(
        RecurrenceInput(
            contract="63100862",
            payer_tax_id="123.456.789-09",
            payer_name="Fulano de Tal",
            start_date="2024-04-01",
            frequency="MENSAL",
            retry_policy="NAO_PERMITE",
            minimum_amount="50",
        ),
    )
    assert json.loads(body) == {
        "vinculo": {
            "contrato": "63100862",
            "devedor": {"cpf": "12345678909", "nome": "Fulano de Tal"},
        },
        "calendario": {"dataInicial": "2024-04-01", "periodicidade": "MENSAL"},
        "valor": {"valorMinimoRecebedor": "50.00"},
        "politicaRetentativa": "NAO_PERMITE",
    }


def test_the_id_of_a_recurrence_is_trimmed_in_a_charge() -> None:
    """A charge takes the id trimmed, and the id says when it was made (R1, R9)."""
    padded = f" {ID} "
    body = pix_automatic.build_charge(
        RecurringChargeInput(
            recurrence_id=padded,
            amount="106.07",
            due_date="2024-04-15",
            account="012682",
            account_type="CORRENTE",
        ),
    )
    assert json.loads(body) == {
        "idRec": ID,
        "calendario": {"dataDeVencimento": "2024-04-15"},
        "valor": {"original": "106.07"},
        "ajusteDiaUtil": True,
        "recebedor": {"conta": "012682", "tipoConta": "CORRENTE"},
    }
    assert pix_automatic.get_recurrence_info(padded).created_on == "2024-01-15"


def test_a_rejection_says_why() -> None:
    """The reason of a rejection comes from `encerramento.rejeicao` (R14, R15)."""
    encerramento = {"rejeicao": {"codigo": "AP13", "descricao": "Rejeitada pelo pagador"}}
    body = json.dumps(
        {"recs": [{"idRec": ID, "status": "REJEITADA", "encerramento": encerramento}]},
    )
    assert pix_automatic.get_recurrences(body) == [
        pix_automatic.RecurrenceNotice(
            recurrence_id=ID,
            status="REJEITADA",
            reason_code="AP13",
            reason="Rejeitada pelo pagador",
        ),
    ]


def test_a_confirmation_reads_back_with_the_payer_account() -> None:
    """The confirmation carries the payer's branch, account and ISPB (R9, R10, R11)."""
    body = pix_automatic.build_confirmation(
        ConfirmationInput(
            recurrence_id=ID,
            expires_at="2023-12-20T12:17:11.926Z",
            payer_tax_id="12345678909",
            ispb="91193552",
            account="550689",
            branch="2569",
        ),
    )
    assert json.loads(body)["destinatario"] == {
        "agencia": "2569",
        "conta": "550689",
        "cpf": "12345678909",
        "ispbParticipante": "91193552",
    }
