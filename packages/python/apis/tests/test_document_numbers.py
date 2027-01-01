# Copyright 2023-2026 Pietro Bondioli
"""The number checks of `received_invoice`: every value with one character changed is refused."""

from collections.abc import Callable

import pytest

from brasil_interface_apis._document_numbers import cnpj_of, cpf_of, nfe_key_of

CNPJ = "12ABC34501DE35"
KEY = "35261211222333000181550010000000011000000018"


@pytest.mark.parametrize(
    ("read", "good", "masked"),
    [
        (cnpj_of, CNPJ, "12.abc.345/01de-35"),
        (cnpj_of, "11222333000181", " 11.222.333/0001-81\u00a0"),
        (cpf_of, "11144477735", "111.444.777-35"),
        (cpf_of, "52998224725", "529.982.247-25"),
        (nfe_key_of, KEY, "3526 1211 2223 3300 0181 5500 1000 0000 0110 0000 0018"),
    ],
)
def test_reads_a_number(read: Callable[[object], str | None], good: str, masked: str) -> None:
    """The mask, spaces around and small letters go (C-NORM)."""
    assert (read(good), read(masked)) == (good, good)
    changed = [good[:i] + ("2" if c == "1" else "1") + good[i + 1 :] for i, c in enumerate(good)]
    assert [value for value in changed if read(value) is not None] == []
    for bad in ("", good[1:], good + "0", good + "\n0", good + " " * 257, f"{good[:3]}_{good[3:]}"):
        assert read(bad) is None
    for other in (None, 1, good.encode(), int("1" * 11)):
        assert read(other) is None


@pytest.mark.parametrize("digit", "0123456789")
def test_refuses_a_cpf_of_one_digit(digit: str) -> None:
    """Eleven equal digits are no CPF, though the check digits are right."""
    assert cpf_of(digit * 11) is None


def test_folds_only_ascii_letters() -> None:
    """U+017F in capital is S, and would make another text a number (C-NORM)."""
    assert cnpj_of("12.\u017fbc.345/01de-35") is None
    assert cpf_of("1234567890\u0669") is None
