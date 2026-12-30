# Copyright 2023-2026 Pietro Bondioli
"""National NFS-e DPS identifier (nfseDps.R1 to R3)."""

from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, nfse_dps
from brasil_interface.nfse_dps import NfseDpsIdInfo, NfseDpsIdInput

CNPJ_ID = "DPS355030824730000500010100001000000000000001"
CNPJ_ALNUM_ID = "DPS3550308212ABC34501DE3500001000000000000001"
CPF_ID = "DPS355030810001234567890900001000000000000001"


@pytest.mark.parametrize(
    "value",
    [
        CNPJ_ID,
        CNPJ_ALNUM_ID,
        CNPJ_ALNUM_ID.lower(),
        CPF_ID,
        "DPS 3550308 247300005000101 00001 000000000000001",
    ],
)
def test_is_valid_id_accepts_v101_and_v102_ids(value: str) -> None:
    """Valid numeric and alphanumeric DPS identifiers pass R1."""
    assert nfse_dps.is_valid_id(value)


@pytest.mark.parametrize(
    "value",
    [
        "DPS355030811111234567890900001000000000000001",
        "DPS35503081000A234567890900001000000000000001",
        "DPS355030834730000500010100001000000000000001",
        "NFS355030824730000500010100001000000000000001",
        "DPS355030A24730000500010100001000000000000001",
        "DPS35503082473000050001010000A000000000000001",
        CNPJ_ID[:-1],
        "",
        " " * 220 + CNPJ_ID,
        cast("str", None),
        cast("str", 1),
    ],
)
def test_is_valid_id_rejects_bad_values(value: str) -> None:
    """Bad shapes, non-strings, and over-cap values return False without raising."""
    assert not nfse_dps.is_valid_id(value)


def test_parse_id_reads_cnpj_and_cpf_fields() -> None:
    """CPF insc strips the leading 000; CNPJ insc keeps all 14 characters (R2)."""
    assert nfse_dps.parse_id(CNPJ_ID) == NfseDpsIdInfo(
        municipality_code="3550308",
        insc_type="2",
        insc="47300005000101",
        series="00001",
        number="000000000000001",
    )
    assert nfse_dps.parse_id(CNPJ_ALNUM_ID.lower()).insc == "12ABC34501DE35"
    assert nfse_dps.parse_id(CPF_ID) == NfseDpsIdInfo(
        municipality_code="3550308",
        insc_type="1",
        insc="12345678909",
        series="00001",
        number="000000000000001",
    )


def test_parse_id_raises_invalid_input_for_bad_value() -> None:
    """Invalid values raise invalid_input naming nfseDps.R1."""
    with pytest.raises(BrasilInterfaceError) as caught:
        nfse_dps.parse_id("bad")
    assert caught.value.kind == ErrorKind.INVALID_INPUT
    assert caught.value.function == "nfseDps.parseId"
    assert caught.value.rule == "nfseDps.R1"


def test_build_id_builds_cnpj_and_cpf_ids() -> None:
    """build_id trims fields, upper-cases ASCII insc, and zero-pads CPF/series/number (R3)."""
    assert nfse_dps.build_id(NfseDpsIdInput("3550308", "2", "47300005000101", "1", "1")) == CNPJ_ID
    assert (
        nfse_dps.build_id(NfseDpsIdInput(" 3550308 ", " 2 ", " 12abc34501de35 ", " 1 ", " 1 "))
        == CNPJ_ALNUM_ID
    )
    assert nfse_dps.build_id(NfseDpsIdInput("3550308", "1", "12345678909", "1", "1")) == CPF_ID


@pytest.mark.parametrize(
    "args",
    [
        ("355030", "2", "47300005000101", "1", "1"),
        ("\ufeff3550308", "2", "47300005000101", "1", "1"),
        ("3550308", "3", "47300005000101", "1", "1"),
        ("3550308", "1", "1234567890", "1", "1"),
        ("3550308", "1", "1234567890A", "1", "1"),
        ("3550308", "2", "4730000500010", "1", "1"),
        ("3550308", "2", "4730000500010-", "1", "1"),
        ("3550308", "2", "47300005000101", "", "1"),
        ("3550308", "2", "47300005000101", "123456", "1"),
        ("3550308", "2", "47300005000101", "1", ""),
        ("3550308", "2", "47300005000101", "1", "1234567890123456"),
        ("3550308", "2", "4730000500010\u0661", "1", "1"),
        (cast("str", None), "2", "47300005000101", "1", "1"),
    ],
)
def test_build_id_rejects_bad_fields(args: tuple[str, str, str, str, str]) -> None:
    """Out-of-shape or non-string fields raise invalid_input naming nfseDps.R3."""
    with pytest.raises(BrasilInterfaceError) as caught:
        nfse_dps.build_id(NfseDpsIdInput(*args))
    assert caught.value.kind == ErrorKind.INVALID_INPUT
    assert caught.value.function == "nfseDps.buildId"
    assert caught.value.rule == "nfseDps.R3"


def test_build_id_rejects_non_input_record() -> None:
    """Passing a non-NfseDpsIdInput raises invalid_input naming nfseDps.R3."""
    with pytest.raises(BrasilInterfaceError) as caught:
        nfse_dps.build_id(cast("NfseDpsIdInput", "bad"))
    assert caught.value.kind == ErrorKind.INVALID_INPUT
    assert caught.value.function == "nfseDps.buildId"
    assert caught.value.rule == "nfseDps.R3"
