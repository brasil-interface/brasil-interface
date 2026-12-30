# Copyright 2023-2026 Pietro Bondioli
"""NF-e/NFC-e SEFAZ status and rejection codes (cStat) (nfeRejection.R1 to R3)."""

from typing import cast

import pytest

from brasil_interface import nfe_rejection
from brasil_interface.nfe_rejection import NfeRejectionInfo


def test_is_valid_accepts_the_three_digits_with_spaces_at_any_place_and_at_the_ends() -> None:
    """Spaces at the ends and inside are removed before the check (R1, R2)."""
    assert nfe_rejection.is_valid("100")
    assert nfe_rejection.is_valid("204")
    assert nfe_rejection.is_valid("301")
    assert nfe_rejection.is_valid("1000")
    assert nfe_rejection.is_valid("1368")
    assert nfe_rejection.is_valid(" 204 ")
    assert nfe_rejection.is_valid("2 04")


@pytest.mark.parametrize(
    "value",
    ["000", "20", "2040", "20400", "20A", "", "   ", "\uff12\uff10\uff14"],
)
def test_is_valid_rejects_unknown_codes_and_wrong_shapes(value: str) -> None:
    """An unknown code, a wrong length and non-ASCII digits are rejected (R1, R2)."""
    assert not nfe_rejection.is_valid(value)


def test_is_valid_is_false_for_a_value_that_is_not_text_or_is_over_the_cap() -> None:
    """A non-string or a value over 256 code points is false, never a raise (C-NORM-8)."""
    assert not nfe_rejection.is_valid(cast("str", None))
    assert not nfe_rejection.is_valid("2" * 257)


def test_get_returns_the_record_of_a_code() -> None:
    """The record: the code, category, official MOC 7.0 message and optional fix (R3)."""
    assert nfe_rejection.get("100") == NfeRejectionInfo(
        code="100",
        category="processing",
        message="Autorizado o uso da NF-e",
        fix=None,
    )
    assert nfe_rejection.get(" 204 ") == NfeRejectionInfo(
        code="204",
        category="rejected",
        message="Rejeição: Duplicidade de NF-e [nRec:999999999999999]",
        fix=(
            "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada "
            "anteriormente."
        ),
    )
    denied = nfe_rejection.get("301")
    assert denied is not None
    assert denied.category == "denied"
    assert denied.message == "Uso Denegado: Irregularidade fiscal do emitente"
    assert denied.fix == (
        "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir "
        "novas notas."
    )
    assert nfe_rejection.get("1000") == NfeRejectionInfo(
        code="1000",
        category="rejected",
        message="Município do fato gerador do IBS informado indevidamente",
        fix=None,
    )
    assert nfe_rejection.get("1368") == NfeRejectionInfo(
        code="1368",
        category="rejected",
        message="Código de Crédito Presumido (cCredPres) da Operação não permitido [nItem: 999]",
        fix=None,
    )


@pytest.mark.parametrize("value", ["000", "20A", "", cast("str", None)])
def test_get_gives_none_for_an_unknown_code_or_a_malformed_key(value: str) -> None:
    """Get never raises for its key: none for anything outside the bundled table (C-NULL-1)."""
    assert nfe_rejection.get(value) is None
