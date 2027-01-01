# Copyright 2023-2026 Pietro Bondioli
"""Unit tests covering every SICONFI validation, pagination and shape path."""

from collections.abc import Callable

import pytest

from brasil_interface_apis import _json, siconfi
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from tests.support import Request


def _expect(fn: Callable[[], object], kind: ApiErrorKind, rule: str) -> None:
    with pytest.raises(BrasilInterfaceApiError) as caught:
        fn()
    assert caught.value.kind == kind
    assert caught.value.rule == rule


def test_validation_and_option_errors() -> None:
    """Invalid query records, powers, annexes and enum options fail before any request."""
    bad_year: int = True
    _expect(lambda: siconfi.get_rreo("bad"), ApiErrorKind.INVALID_ARGUMENT, "siconfi.R4")  # type: ignore[arg-type]
    _expect(lambda: siconfi.get_rgf("bad"), ApiErrorKind.INVALID_ARGUMENT, "siconfi.R5")  # type: ignore[arg-type]
    _expect(lambda: siconfi.get_dca("bad"), ApiErrorKind.INVALID_ARGUMENT, "siconfi.R6")  # type: ignore[arg-type]
    _expect(
        lambda: siconfi.get_rreo(siconfi.RreoQuery(bad_year, 1, 35)),
        ApiErrorKind.INVALID_INPUT,
        "siconfi.R4",
    )
    _expect(
        lambda: siconfi.get_rreo(
            siconfi.RreoQuery(2024, 1, 35, statement_type="bad"),  # type: ignore[arg-type]
        ),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R4",
    )
    _expect(
        lambda: siconfi.get_rreo(
            siconfi.RreoQuery(2024, 1, 35, annex=123),  # type: ignore[arg-type]
        ),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R7",
    )
    _expect(
        lambda: siconfi.get_rreo(siconfi.RreoQuery(2024, 1, 35, annex="a" * 257)),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R7",
    )
    _expect(
        lambda: siconfi.get_rreo(siconfi.RreoQuery(2024, 1, 35, annex="a\ud800")),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R7",
    )
    _expect(
        lambda: siconfi.get_rreo(siconfi.RreoQuery(2024, 1, 35, annex="   ")),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R7",
    )
    _expect(
        lambda: siconfi.get_rgf(siconfi.RgfQuery(2024, 1, 35, 1)),  # type: ignore[arg-type]
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R5",
    )
    _expect(
        lambda: siconfi.get_rgf(siconfi.RgfQuery(2024, 1, 35, "E" * 257)),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R5",
    )
    _expect(
        lambda: siconfi.get_rgf(siconfi.RgfQuery(2024, 1, 35, "E\ud800")),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R5",
    )
    _expect(
        lambda: siconfi.get_rgf(siconfi.RgfQuery(2024, 1, 35, "EE")),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R5",
    )
    _expect(
        lambda: siconfi.get_rgf(siconfi.RgfQuery(2024, 3, 35, "E", periodicity="semestral")),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R5",
    )
    _expect(
        lambda: siconfi.get_rgf(
            siconfi.RgfQuery(2024, 1, 35, "E", periodicity="bad"),  # type: ignore[arg-type]
        ),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R5",
    )
    _expect(
        lambda: siconfi.get_rgf(
            siconfi.RgfQuery(2024, 1, 35, "E", statement_type="bad"),  # type: ignore[arg-type]
        ),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R5",
    )
    _expect(
        lambda: siconfi.get_dca(siconfi.DcaQuery(0, 35, annex="   ")),
        ApiErrorKind.INVALID_ARGUMENT,
        "siconfi.R6",
    )
    assert _json.record("siconfi.getRreo", siconfi.RreoQuery, "bad") == "bad"
    _expect(
        lambda: _json.record("siconfi.getRreo", siconfi.RreoQuery, {"extra": 1}),
        ApiErrorKind.INVALID_ARGUMENT,
        "C-OPT-1",
    )


def test_pagination_and_annex_paths(offline: Callable[[str], list[Request]]) -> None:
    """Pagination errors, annex query params and capital flags are enforced."""
    offline('{"items": [], "hasMore": "yes"}')
    _expect(siconfi.list_entities, ApiErrorKind.UPSTREAM, "siconfi.R2")

    offline('{"items": [{}], "hasMore": true}')
    _expect(siconfi.list_entities, ApiErrorKind.UPSTREAM, "siconfi.R2")

    reqs = offline(
        '{"items": [{"exercicio": 2024, "periodo": 1, "periodicidade": "S",'
        ' "instituicao": "C", "cod_ibge": 4305371, "uf": "RS", "co_poder": "E",'
        ' "populacao": 1, "anexo": "RGF-Anexo 01", "esfera": "M", "rotulo": "L",'
        ' "coluna": "C", "cod_conta": "A", "conta": "D", "valor": -1.5}], "hasMore": false}',
    )
    rows = siconfi.get_rgf(
        siconfi.RgfQuery(
            2024,
            1,
            4305371,
            "e",
            periodicity="semestral",
            statement_type="simplified",
            annex="RGF-Anexo 01",
        ),
    )
    assert len(rows) == 1
    assert "no_anexo=RGF-Anexo%2001" in reqs[-1][1]

    dca_reqs = offline(
        '{"items": [{"exercicio": 2023, "instituicao": "SP", "cod_ibge": 35, "uf": "SP",'
        ' "anexo": "DCA-Anexo I-AB", "rotulo": "L", "coluna": "C", "cod_conta": "A",'
        ' "conta": "D", "valor": 0, "populacao": 1}], "hasMore": false}',
    )
    dca = siconfi.get_dca(siconfi.DcaQuery(2023, 35, annex="DCA-Anexo I-AB"))
    assert len(dca) == 1
    assert "no_anexo=DCA-Anexo%20I-AB" in dca_reqs[-1][1]


def test_a_slash_in_the_annex_is_percent_encoded(
    offline: Callable[[str], list[Request]],
) -> None:
    """Query values use RFC 3986 percent-encoding, a slash included (siconfi.R7)."""
    requests = offline('{"items": [], "hasMore": false}')
    siconfi.get_rreo(siconfi.RreoQuery(2024, 1, 35, annex="A/B C"))
    siconfi.get_rgf(siconfi.RgfQuery(2024, 1, 35, "E", annex="A/B C"))
    siconfi.get_dca(siconfi.DcaQuery(2024, 35, annex="A/B C"))
    assert [path.rpartition("&")[2] for _, path in requests] == ["no_anexo=A%2FB%20C"] * 3
