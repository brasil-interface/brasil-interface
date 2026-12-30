# Copyright 2023-2026 Pietro Bondioli
"""Invented person for tests (testPerson.R1 to R11)."""

import math
from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, cep, cpf, municipality, phone
from brasil_interface.test_person import from_seed


def test_gives_the_same_person_for_the_same_seed_and_another_for_the_next() -> None:
    """The same seed gives the same person, the next seed another one (R2)."""
    assert from_seed(1) == from_seed(1)
    assert from_seed(1) != from_seed(2)


def test_gives_fields_that_fit_each_other() -> None:
    """The CPF, phone, CEP and city fit the UF, and the mother has the same surname (R4 to R8)."""
    for seed in range(1, 501):
        person = from_seed(seed)
        assert cpf.is_valid(person.cpf)
        assert phone.is_valid_mobile(person.phone)
        assert cep.get_state(person.cep).uf == person.uf
        place = municipality.get_by_code(person.municipality_code)
        assert place is not None
        assert (place.name, place.uf) == (person.city, person.uf)
        assert person.name.split(" ")[1] == person.mother_name.split(" ")[1]


@pytest.mark.parametrize("seed", [0, 2_147_483_647, 1.5, math.nan, True, "1", None])
def test_refuses_a_seed_that_is_not_a_whole_number_from_1_to_2147483646(seed: object) -> None:
    """Only a whole number from 1 to 2147483646 is a seed; a bool is not one (R1)."""
    with pytest.raises(BrasilInterfaceError) as caught:
        from_seed(cast("int", seed))
    assert (caught.value.kind, caught.value.rule) == (ErrorKind.INVALID_INPUT, "testPerson.R1")
