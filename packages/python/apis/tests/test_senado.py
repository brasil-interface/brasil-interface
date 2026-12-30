# Copyright 2023-2026 Pietro Bondioli
"""Senado: optional string fields reject non-string values as upstream (senado.R5, senado.R7)."""

from collections.abc import Callable

import pytest

from brasil_interface_apis import senado
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from tests.support import Request


def test_non_string_optional_field_is_upstream(
    offline: Callable[[str], list[Request]],
) -> None:
    """An optional text field carrying a number raises upstream (senado.R5)."""
    offline(
        '{"DetalheParlamentar": {"Parlamentar": {"IdentificacaoParlamentar": {'
        '"CodigoParlamentar": "5672", "NomeParlamentar": "Alan Rick",'
        '"NomeCompletoParlamentar": "Alan Rick Miranda", "SexoParlamentar": "Masculino",'
        '"UfParlamentar": "AC", "EmailParlamentar": 123}}}}',
    )
    with pytest.raises(BrasilInterfaceApiError) as caught:
        senado.get_senator(5672)
    assert caught.value.kind == ApiErrorKind.UPSTREAM


def test_malformed_matter_id_is_upstream(
    offline: Callable[[str], list[Request]],
) -> None:
    """A matter id outside 1..2^53-1 raises upstream (senado.R7)."""
    offline('[{"id": 0, "codigoMateria": 160000, "identificacao": "PL 1", "tramitando": "Sim"}]')
    with pytest.raises(BrasilInterfaceApiError) as caught:
        senado.get_matter(160000)
    assert caught.value.kind == ApiErrorKind.UPSTREAM
