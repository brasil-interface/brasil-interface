# Copyright 2023-2026 Pietro Bondioli
"""Invented person for tests, whose fields fit each other (testPerson.R1 to R11). Test data only."""

from collections.abc import Callable
from dataclasses import dataclass
from typing import Final

from brasil_interface._data import TEST_PERSON_NAMES, TEST_PERSON_PLACES
from brasil_interface._digits import mod11, weighted_sum
from brasil_interface.errors import BrasilInterfaceError, ErrorKind

__all__ = ["FakePerson", "from_seed"]


@dataclass(frozen=True, slots=True)
class FakePerson:
    """What from_seed returns. Every field is invented."""

    name: str
    sex: str
    birth_date: str
    mother_name: str
    cpf: str
    email: str
    phone: str
    street: str
    number: str
    neighborhood: str
    city: str
    municipality_code: str
    uf: str
    cep: str


_FN: Final = "testPerson.fromSeed"
_MODULUS: Final = 2_147_483_647


def _drawer(seed: int) -> Callable[[int], int]:
    """Return the draws of a seed (R2): each call gives the next whole number from 0 to n - 1."""
    state = seed

    def draw(n: int) -> int:
        nonlocal state
        state = (state * 48_271) % _MODULUS
        return state % n

    draw(1)
    draw(1)
    return draw


def _with_check_digit(digits: str) -> str:
    """Return the digits and their next check digit (cpf.R3, cpf.R4)."""
    weights = [len(digits) + 1 - i for i in range(len(digits))]
    return f"{digits}{mod11(weighted_sum(digits, weights))}"


def _cpf_of(region: str, draw: Callable[[int], int]) -> str:
    """Return a CPF whose ninth digit is the fiscal region (R7)."""
    first = draw(9)
    start = first + (1 if first >= int(region) else 0)
    rest = str(draw(10_000_000)).zfill(7)
    return _with_check_digit(_with_check_digit(f"{start}{rest}{region}"))


def from_seed(seed: int) -> FakePerson:
    """Return an invented person for tests. **Test data only**.

    The CPF, the phone and the name can match those of a real person. The same `seed`, a whole
    number from 1 to 2147483646, gives the same person in every language of the library. Raises
    `BrasilInterfaceError` (`invalid_input`) for any other seed.
    """
    if type(seed) is not int or not 1 <= seed < _MODULUS:
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            _FN,
            f"{_FN}: seed must be a whole number from 1 to 2147483646",
            rule="testPerson.R1",
        )
    draw = _drawer(seed)
    female = TEST_PERSON_NAMES["female"]
    male = TEST_PERSON_NAMES["male"]
    family = TEST_PERSON_NAMES["family"]
    # The order of the draws is part of the contract (R2).
    sex = "F" if draw(2) == 0 else "M"
    given = female if sex == "F" else male
    first = given[draw(len(given))]
    i = draw(len(family))
    last = family[(i + 1 + draw(len(family) - 1)) % len(family)]
    mother_name = f"{female[draw(len(female))]} {family[i]}"
    birth_year = 1950 + draw(55)
    birth_month = 1 + draw(12)
    birth_day = 1 + draw(28)
    place = TEST_PERSON_PLACES[draw(len(TEST_PERSON_PLACES))]
    cpf = _cpf_of(place.cpf_region, draw)
    phone = f"{place.ddd}9{str(draw(100_000_000)).zfill(8)}"
    cep_start = int(place.cep_start)
    cep = str(cep_start + draw(int(place.cep_end) - cep_start + 1)).zfill(8)
    number = str(1 + draw(9999))
    return FakePerson(
        name=f"{first} {family[i]} {last}",
        sex=sex,
        birth_date=f"{birth_year}-{str(birth_month).zfill(2)}-{str(birth_day).zfill(2)}",
        mother_name=mother_name,
        cpf=cpf,
        email=f"{first}.{last}.{seed}@example.com".lower(),
        phone=phone,
        street="Rua de Teste",
        number=number,
        neighborhood="Bairro de Teste",
        city=place.city,
        municipality_code=place.municipality_code,
        uf=place.uf,
        cep=cep,
    )
