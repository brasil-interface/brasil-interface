# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for the PNCP public API client."""

import json
from typing import cast

import pytest

from brasil_interface_apis import pncp
from brasil_interface_apis._json import record
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.http import Reply

_SAMPLE_TENDER = {
    "numeroControlePNCP": "11222333000181-1-000001/2026",
    "numeroCompra": "PE-001",
    "anoCompra": 2026,
    "processo": "PROC-001/2026",
    "situacaoCompraNome": "Divulgada no PNCP",
    "orgaoEntidade": {"cnpj": "11222333000181", "razaoSocial": "PREFEITURA EXEMPLO"},
    "unidadeOrgao": {
        "municipioNome": "Vila Exemplo",
        "nomeUnidade": "SECRETARIA EXEMPLO",
        "ufSigla": "SP",
    },
    "modalidadeId": 6,
    "modalidadeNome": "Pregão - Eletrônico",
    "objetoCompra": "Material de escritório.",
    "valorTotalEstimado": 100.5,
    "dataPublicacaoPncp": "2026-12-01T09:00:00",
}


def _stub_get(monkeypatch: pytest.MonkeyPatch, status: int, body: object = "") -> None:
    text = body if isinstance(body, str) else json.dumps(body)

    def fake_get(*_a: object, **_kw: object) -> Reply:
        return Reply(status, text)

    monkeypatch.setattr(pncp, "get", fake_get)


def _no_request(*_a: object, **_kw: object) -> None:
    msg = "unexpected request"
    raise AssertionError(msg)


def test_list_tenders_validation(monkeypatch: pytest.MonkeyPatch) -> None:
    """Reject bad TenderQuery values before sending any HTTP request."""
    monkeypatch.setattr(pncp, "get", _no_request)

    bad_args: list[tuple[object, ApiErrorKind]] = [
        ("not-a-query", ApiErrorKind.INVALID_ARGUMENT),
        (pncp.TenderQuery(cast("str", 123), "2026-12-02", 6), ApiErrorKind.INVALID_ARGUMENT),
        (pncp.TenderQuery("bad", "2026-12-02", 6), ApiErrorKind.INVALID_INPUT),
        (pncp.TenderQuery("2026-02-30", "2026-03-01", 6), ApiErrorKind.INVALID_INPUT),
        (pncp.TenderQuery("2026-12-05", "2026-12-01", 6), ApiErrorKind.INVALID_ARGUMENT),
        (pncp.TenderQuery("2026-12-01", "2026-12-02", 0), ApiErrorKind.INVALID_ARGUMENT),
        (pncp.TenderQuery("2026-12-01", "2026-12-02", 6, 0), ApiErrorKind.INVALID_ARGUMENT),
    ]
    for query, kind in bad_args:
        with pytest.raises(BrasilInterfaceApiError) as exc:
            pncp.list_tenders(cast("pncp.TenderQuery", query))
        assert exc.value.kind is kind

    assert record("pncp.listTenders", pncp.TenderQuery, "raw") == "raw"
    with pytest.raises(BrasilInterfaceApiError) as exc:
        record(
            "pncp.listTenders",
            pncp.TenderQuery,
            {"startDate": "2026-12-01", "endDate": "2026-12-02", "modality": 6, "extra": 1},
        )
    assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
    parsed = record(
        "pncp.listTenders",
        pncp.TenderQuery,
        {"startDate": "2026-12-01", "endDate": "2026-12-02"},
    )
    assert parsed.modality is None  # type: ignore[comparison-overlap]


def test_list_tenders_replies_and_errors(monkeypatch: pytest.MonkeyPatch) -> None:
    """Handle 204, fallback hasMore, 404, and malformed JSON shapes."""
    _stub_get(monkeypatch, 204, "")
    assert pncp.list_tenders(pncp.TenderQuery("2099-01-01", "2099-01-02", 6)) == pncp.TenderPage(
        (),
        has_more=False,
    )

    _stub_get(
        monkeypatch,
        200,
        {
            "data": [
                {
                    k: v
                    for k, v in _SAMPLE_TENDER.items()
                    if k not in ("processo", "valorTotalEstimado")
                },
            ],
            "numeroPagina": 1,
            "totalPaginas": 2,
        },
    )
    page = pncp.list_tenders(pncp.TenderQuery("2026-12-01", "2026-12-02", 6))
    assert page.has_more is True
    assert page.items[0].process is None
    assert page.items[0].estimated_total is None

    _stub_get(monkeypatch, 404, {})
    with pytest.raises(BrasilInterfaceApiError) as exc:
        pncp.list_tenders(pncp.TenderQuery("2026-12-01", "2026-12-02", 999))
    assert exc.value.kind is ApiErrorKind.NOT_FOUND

    bad_bodies: list[object] = [
        {"numeroPagina": 1, "totalPaginas": 1},
        {"data": [_SAMPLE_TENDER]},
        {"data": [{**_SAMPLE_TENDER, "anoCompra": True}], "paginasRestantes": 0},
        {"data": [{**_SAMPLE_TENDER, "processo": 123}], "paginasRestantes": 0},
    ]
    for body in bad_bodies:
        _stub_get(monkeypatch, 200, body)
        with pytest.raises(BrasilInterfaceApiError) as exc:
            pncp.list_tenders(pncp.TenderQuery("2026-12-01", "2026-12-02", 6))
        assert exc.value.kind is ApiErrorKind.UPSTREAM


def test_get_organ_validation_and_replies(monkeypatch: pytest.MonkeyPatch) -> None:
    """Validate CNPJ inputs and parse organ replies including 404 and bad shapes."""
    monkeypatch.setattr(pncp, "get", _no_request)
    with pytest.raises(BrasilInterfaceApiError) as exc:
        pncp.get_organ(cast("str", 123))
    assert exc.value.kind is ApiErrorKind.INVALID_INPUT
    with pytest.raises(BrasilInterfaceApiError) as exc:
        pncp.get_organ("1" * 257)
    assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
    with pytest.raises(BrasilInterfaceApiError) as exc:
        pncp.get_organ("123")
    assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT

    _stub_get(monkeypatch, 404, {})
    assert pncp.get_organ("11444777000161") is None

    _stub_get(
        monkeypatch,
        200,
        {
            "cnpj": "11222333000181",
            "razaoSocial": "EXEMPLO",
            "statusAtivo": True,
            "validado": False,
        },
    )
    organ = pncp.get_organ("11.222.333/0001-81")
    assert organ is not None
    assert organ.trade_name is None
    assert organ.active is True
    assert organ.validated is False

    _stub_get(
        monkeypatch,
        200,
        {
            "cnpj": "11222333000181",
            "razaoSocial": "EXEMPLO",
            "statusAtivo": "yes",
            "validado": True,
        },
    )
    with pytest.raises(BrasilInterfaceApiError) as exc:
        pncp.get_organ("11222333000181")
    assert exc.value.kind is ApiErrorKind.UPSTREAM
