# Copyright 2023-2026 Pietro Bondioli
"""TCU Open Data unit tests covering malformed dates not hit by shared replay cases."""

from collections.abc import Callable

import pytest

from brasil_interface_apis import tcu
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from tests.support import Request


def test_a_non_dd_mm_yyyy_session_date_is_upstream(
    offline: Callable[[str], list[Request]],
) -> None:
    """A session date not written as DD/MM/YYYY raises an upstream shape error."""
    offline(
        '[{"key": "ACORDAO-COMPLETO-0000001", "tipo": "ACÓRDÃO", "anoAcordao": "2025",'
        ' "titulo": "Acórdão 1/2025", "numeroAcordao": "1", "numeroAta": null,'
        ' "colegiado": "Plenário", "dataSessao": "2025-02-01", "relator": "Relator",'
        ' "situacao": "OFICIALIZADO", "sumario": null, "urlArquivo": null,'
        ' "urlArquivoPdf": null, "urlAcordao": null}]',
    )
    with pytest.raises(BrasilInterfaceApiError) as caught:
        tcu.list_rulings(0, 1)
    assert caught.value.kind == ApiErrorKind.UPSTREAM
