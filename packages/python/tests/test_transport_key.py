# Copyright 2023-2026 Pietro Bondioli
"""CT-e and MDF-e access keys (cteKey and mdfeKey, R1 to R18), one test set per area."""

import dataclasses
import json
import re
from dataclasses import dataclass, replace
from types import ModuleType
from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, cte_key, mdfe_key
from brasil_interface._eval import respond
from brasil_interface._json import camel

CTE = "35260747300005000101570010000000011000000010"
MDFE = "35260747300005000101580010000000011000000014"
NFE = "35260747300005000101550010000000011000000013"
# The fields of the key, as build takes them: series and number without zeros on the left (R15).
FIELDS = {
    "uf": "35",
    "year_month": "2026-07",
    "issuer": "47300005000101",
    "series": "1",
    "number": "1",
    "emission_type": "1",
    "numeric_code": "00000001",
}
# What getInfo returns for CTE and MDFE: the series and number padded, and no model or digit.
INFO = {
    "uf": "35",
    "year_month": "2026-07",
    "issuer": "47300005000101",
    "series": "001",
    "number": "000000001",
    "emission_type": "1",
    "numeric_code": "00000001",
}


@dataclass(frozen=True, slots=True)
class Area:
    """One area under test: its module, prefix, own key, a key of the other area, and model."""

    api: ModuleType
    domain: str
    key: str
    other: str
    model: str


AREAS = [
    pytest.param(Area(cte_key, "cteKey", CTE, MDFE, "57"), id="cteKey"),
    pytest.param(Area(mdfe_key, "mdfeKey", MDFE, CTE, "58"), id="mdfeKey"),
]


def cte_input(**changes: object) -> cte_key.CteKeyInput:
    """Return the CT-e record of the example, with some fields changed."""
    return replace(cte_key.CteKeyInput(**FIELDS, model="57"), **changes)


def mdfe_input(**changes: object) -> mdfe_key.MdfeKeyInput:
    """Return the MDF-e record of the example, with some fields changed."""
    return replace(mdfe_key.MdfeKeyInput(**FIELDS), **changes)


@pytest.mark.parametrize("area", AREAS)
def test_is_valid_accepts_its_own_key_and_refuses_the_rest(area: Area) -> None:
    """Its own key is valid. A wrong digit, another model, an NF-e key and non-text are not."""
    assert area.api.is_valid(area.key)
    assert not area.api.is_valid(f"{area.key[:43]}9")
    assert not area.api.is_valid(area.other)
    assert not area.api.is_valid(NFE)
    assert not area.api.is_valid(cast("str", None))


@pytest.mark.parametrize("area", AREAS)
def test_format_and_parse_do_not_check_the_digit(area: Area) -> None:
    """Format groups by four (R9) and parse gives the canonical form (R10), a wrong digit or not."""
    wrong = f"{area.key[:43]}9"
    assert area.api.format(wrong) == " ".join(re.findall(".{4}", wrong))
    assert area.api.parse(f" {area.api.format(wrong)} ") == wrong


@pytest.mark.parametrize("area", AREAS)
def test_bad_shape_names_the_rule_it_breaks(area: Area) -> None:
    """Length (R1), symbol (R2), layout (R4) and model (R5) each name their rule, in every call."""
    cases = [
        (area.key[1:], "R1"),
        ("", "R1"),
        ("1" * 257, "R1"),
        (cast("str", None), "R1"),
        (area.key.replace("3526", "35-26"), "R2"),
        (f"A{area.key[1:]}", "R4"),
        (NFE, "R5"),
    ]
    calls = [
        (area.api.format, "format"),
        (area.api.parse, "parse"),
        (area.api.get_info, "getInfo"),
    ]
    for value, rule in cases:
        for call, fn in calls:
            with pytest.raises(BrasilInterfaceError) as caught:
                call(value)
            assert caught.value.kind == ErrorKind.INVALID_INPUT
            assert caught.value.function == f"{area.domain}.{fn}"
            assert caught.value.rule == f"{area.domain}.{rule}"


@pytest.mark.parametrize("area", AREAS)
def test_get_info_reads_the_fields_of_a_valid_key_only(area: Area) -> None:
    """Each field comes from its positions (R7), the year as 20AA (R8). A wrong digit is refused."""
    info = dataclasses.asdict(area.api.get_info(area.key))
    assert info == {**INFO, "model": area.model, "check_digit": area.key[43]}
    with pytest.raises(BrasilInterfaceError) as caught:
        area.api.get_info(f"{area.key[:43]}9")
    assert caught.value.kind == ErrorKind.INVALID_CHECK_DIGIT
    assert caught.value.function == f"{area.domain}.getInfo"
    assert caught.value.rule == f"{area.domain}.R6"


def test_build_pads_the_fields_and_computes_the_digit() -> None:
    """The series and number are padded to 3 and 9 digits, the digit is computed (R11)."""
    assert cte_key.build(cte_input()) == CTE
    assert mdfe_key.build(mdfe_input()) == MDFE


@pytest.mark.parametrize(
    ("issuer", "expected"),
    [
        ("47.300.005/0001-01", "47300005000101"),
        ("12.abc.345/01de-35", "12ABC34501DE35"),
        ("172.868.097-25", "00017286809725"),
        ("00017286809725", "00017286809725"),
    ],
)
def test_build_takes_a_cnpj_or_a_cpf_masked_or_not(issuer: str, expected: str) -> None:
    """A CNPJ as it is, or a CPF with three zeros on the left, masked or not (R14)."""
    assert cte_key.get_info(cte_key.build(cte_input(issuer=issuer))).issuer == expected


@pytest.mark.parametrize(
    ("field", "value", "rule"),
    [
        ("uf", "20", "R12"),
        ("year_month", "2008-12", "R13"),
        ("year_month", "2026-13", "R13"),
        ("issuer", "00000000000000", "R14"),
        ("issuer", "00117286809725", "R14"),
        ("model", "55", "R5"),
        ("model", "toString", "R5"),
        ("series", "1000", "R15"),
        ("number", "000", "R15"),
        ("emission_type", "2", "R16"),
        ("emission_type", "", "R16"),
        ("emission_type", "13", "R16"),
        ("numeric_code", "1", "R17"),
        ("number", 1, "R11"),
        ("uf", None, "R11"),
    ],
)
def test_build_refuses_the_wrong_field_by_its_rule_and_spec_name(
    field: str,
    value: object,
    rule: str,
) -> None:
    """The first wrong field raises invalid_argument, with its rule and spec name (R11 to R17)."""
    with pytest.raises(BrasilInterfaceError) as caught:
        cte_key.build(cte_input(**{field: value}))
    assert caught.value.kind == ErrorKind.INVALID_ARGUMENT
    assert caught.value.function == "cteKey.build"
    assert caught.value.rule == f"cteKey.{rule}"
    assert caught.value.field == camel(field)


def test_build_checks_fields_in_key_order_and_the_mdfe_model_is_fixed() -> None:
    """The first wrong field in key order is named. An MDF-e key is model 58, from 2012."""
    with pytest.raises(BrasilInterfaceError) as caught:
        mdfe_key.build(mdfe_input(number="0", numeric_code="x"))
    assert caught.value.rule == "mdfeKey.R15"
    assert caught.value.field == "number"
    with pytest.raises(BrasilInterfaceError) as caught:
        mdfe_key.build(mdfe_input(year_month="2011-12"))
    assert caught.value.rule == "mdfeKey.R13"


@pytest.mark.parametrize(
    ("issuer", "series", "emission_type", "rule"),
    [
        ("17286809725", "920", "1", None),
        ("17286809725", "969", "1", None),
        ("17286809725", "1", "3", None),
        ("17286809725", "1", "1", "mdfeKey.R18"),
        ("17286809725", "919", "1", "mdfeKey.R18"),
        ("17286809725", "970", "1", "mdfeKey.R18"),
        ("47300005000101", "919", "1", None),
        ("47300005000101", "920", "1", "mdfeKey.R18"),
        ("47300005000101", "969", "3", "mdfeKey.R18"),
    ],
)
def test_the_series_of_an_mdfe_fits_the_issuer(
    issuer: str,
    series: str,
    emission_type: str,
    rule: str | None,
) -> None:
    """A person takes 920 to 969, or any series in emission type 3. A company, the rest (R18)."""
    fields = mdfe_input(issuer=issuer, series=series, emission_type=emission_type)
    if rule is None:
        assert mdfe_key.get_info(mdfe_key.build(fields)).series == series.zfill(3)
        return
    with pytest.raises(BrasilInterfaceError) as caught:
        mdfe_key.build(fields)
    assert (caught.value.rule, caught.value.field) == (rule, "series")


def test_build_refuses_an_argument_that_is_not_a_record() -> None:
    """A value that is not a record is refused as the fields (R11)."""
    with pytest.raises(BrasilInterfaceError) as caught:
        mdfe_key.build(cast("mdfe_key.MdfeKeyInput", None))
    assert caught.value.kind == ErrorKind.INVALID_ARGUMENT
    assert caught.value.rule == "mdfeKey.R11"
    assert caught.value.field == "fields"


def test_the_adapter_refuses_a_model_in_the_mdfe_record() -> None:
    """A field the record does not declare is invalid_argument (C-OPT-1), also via the adapter."""
    wire = {camel(name): value for name, value in FIELDS.items()}
    request = {"fn": "mdfeKey.build", "args": [{**wire, "model": "58"}]}
    error = cast("dict[str, str]", respond(json.dumps(request).encode())["error"])
    assert error["rule"] == "C-OPT-1"
    assert error["field"] == "model"
