# Copyright 2023-2026 Pietro Bondioli
"""Document scan: find and mask CPFs and CNPJs in a text (documentScan.R1 to R10)."""

import time
from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, document_scan
from brasil_interface.document_scan import DocumentMatch

CPF = "17286809725"
CNPJ = "12.abc.345/01de-35"
MAX = 1_000_000
SECONDS = 5


def test_finds_each_document_with_its_position_in_code_points() -> None:
    """An emoji counts as one code point, so the positions are code point counts (R7)."""
    assert document_scan.find(f"😀 {CPF}, 😀{CNPJ}") == [
        DocumentMatch("cpf", CPF, 2, 13),
        DocumentMatch("cnpj", "12ABC34501DE35", 16, 34),
    ]


def test_masks_each_document_and_keeps_the_rest() -> None:
    """A CPF shows positions 4 to 9, a CNPJ shows nothing, the rest stays (R8 to R10)."""
    assert document_scan.mask(f"a {CPF}\n{CNPJ} b") == "a ***.868.097-**\n**.***.***/****-** b"


def test_goes_on_from_the_next_position_after_a_refused_candidate() -> None:
    """A refused candidate restarts one code point on, so a valid one inside is found (R6)."""
    assert document_scan.find(f"172.868.097-26.{CPF}") == [DocumentMatch("cpf", CPF, 15, 26)]
    assert document_scan.find("00000000000000 111.111.111-11") == []


def test_a_cnpj_of_only_zeros_does_not_count() -> None:
    """Zeros pass the check digits of a CNPJ, so R5 has to refuse them."""
    assert document_scan.find("00.000.000/0000-00") == []


def test_finds_a_document_inside_a_url_or_after_an_underscore() -> None:
    """A slash or an underscore is not an ASCII letter or digit, so it is a border (R4)."""
    assert document_scan.find(f"/users/{CPF}/") == [DocumentMatch("cpf", CPF, 7, 18)]
    assert document_scan.find(f"_{CPF}") == [DocumentMatch("cpf", CPF, 1, 12)]


def test_a_document_in_another_form_or_inside_a_longer_number_is_not_found() -> None:
    """Spaces between the groups, or a longer number around the document, are not found (R2, R4)."""
    assert document_scan.find("172 868 097 25") == []
    assert document_scan.find("172868097251") == []


def test_a_cnpj_with_lower_case_letters_is_found_in_upper_case() -> None:
    """A lower-case letter counts as upper case, so the value is canonical (R3)."""
    assert document_scan.find(CNPJ) == [DocumentMatch("cnpj", "12ABC34501DE35", 0, 18)]


def test_an_empty_text_has_no_match_and_masks_to_itself() -> None:
    """Empty text is accepted (R1): nothing is found and nothing changes."""
    assert document_scan.find("") == []
    assert document_scan.mask("") == ""


def test_mask_is_stable_when_applied_again() -> None:
    """What mask writes is not a candidate, so a second mask changes nothing (R10)."""
    once = document_scan.mask(f"cpf {CPF} e {CNPJ}")
    assert document_scan.mask(once) == once


@pytest.mark.parametrize("name", ["find", "mask"])
@pytest.mark.parametrize("value", [None, 17286809725, "\ud800a", "a\udfff"])
def test_refuses_what_is_not_text_with_documentscan_r1(name: str, value: object) -> None:
    """A value that is not text, or has a lone surrogate, raises invalid_input (R1)."""
    fn = getattr(document_scan, name)
    with pytest.raises(BrasilInterfaceError) as ctx:
        fn(cast("str", value))
    assert ctx.value.kind == ErrorKind.INVALID_INPUT
    assert ctx.value.function == f"documentScan.{name}"
    assert ctx.value.rule == "documentScan.R1"


def test_takes_1000000_code_points_and_refuses_one_more() -> None:
    """The cap counts code points, not bytes or UTF-16 units (R1)."""
    tail = f" {CPF}"
    text = "😀" * (MAX - len(tail)) + tail
    assert document_scan.find(text) == [DocumentMatch("cpf", CPF, MAX - len(CPF), MAX)]
    with pytest.raises(BrasilInterfaceError) as ctx:
        document_scan.find(f"{text} ")
    assert ctx.value.rule == "documentScan.R1"
    with pytest.raises(BrasilInterfaceError):
        document_scan.mask(f"{text} ")


def test_answers_fast_on_text_full_of_near_matches() -> None:
    """60,000 near matches are refused in linear time (R6)."""
    start = time.perf_counter()
    assert document_scan.find("172.868.097-26." * 60_000) == []
    assert time.perf_counter() - start < SECONDS
