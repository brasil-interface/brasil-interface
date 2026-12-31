# Copyright 2023-2026 Pietro Bondioli
"""Camara: edge cases not reached by recorded fixtures."""

from collections.abc import Callable
from typing import Any

import pytest

from brasil_interface_apis import camara
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from tests.support import Request


def test_int_field_rejects_bool_non_int_and_out_of_range(
    offline: Callable[[str], list[Request]],
) -> None:
    """Boolean, non-integer, and out-of-range ids are upstream shape errors."""
    for bad_id in ("true", '"1"', "0"):
        offline(
            f'{{"dados": [{{"id": {bad_id}, "nome": "A", "siglaPartido": "PT",'
            ' "siglaUf": "SP", "idLegislatura": 57, "urlFoto": null, "email": null}]}',
        )
        with pytest.raises(BrasilInterfaceApiError) as caught:
            camara.list_deputies("SP")
        assert caught.value.kind == ApiErrorKind.UPSTREAM


def test_get_deputy_keeps_direct_email_and_handles_null_cabinet(
    offline: Callable[[str], list[Request]],
) -> None:
    """A non-null status email is kept and a null cabinet does not fail."""
    offline(
        '{"dados": {"id": 1, "nomeCivil": "Nome Civil", "escolaridade": null,'
        ' "ufNascimento": null, "municipioNascimento": null, "urlWebsite": null,'
        ' "ultimoStatus": {"nome": "Dep", "siglaPartido": "PT", "siglaUf": "SP",'
        ' "idLegislatura": 57, "situacao": "Exercicio", "urlFoto": null,'
        ' "email": "direct@camara.leg.br", "gabinete": null}}}',
    )
    deputy = camara.get_deputy(1)
    assert deputy is not None
    assert deputy.email == "direct@camara.leg.br"


def test_list_bills_rejects_non_int_page() -> None:
    """Non-integer page raises invalid_input before any request."""
    bad_page: Any = "1"
    with pytest.raises(BrasilInterfaceApiError) as caught:
        camara.list_bills("PL", 2024, bad_page)
    assert caught.value.kind == ApiErrorKind.INVALID_INPUT
