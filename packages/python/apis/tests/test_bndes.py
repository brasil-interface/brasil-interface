# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for the BNDES Dados Abertos CKAN v3 client (bndes.R1 to R8)."""

import json
from collections.abc import Callable
from typing import Any

import pytest

from brasil_interface_apis import bndes
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from tests.support import Answer

RESOURCE_SIZE = 512

SUMMARY: dict[str, Any] = {
    "id": "00000000-0000-4000-8000-000000000001",
    "name": "exemplo",
    "title": "Exemplo",
    "notes": None,
    "url": "",
    "organization": None,
    "metadata_modified": None,
    "num_resources": 0,
}

DATASET: dict[str, Any] = {
    "id": "00000000-0000-4000-8000-000000000001",
    "name": "exemplo",
    "title": "Exemplo",
    "notes": "n",
    "url": "https://dadosabertos.bndes.gov.br/dataset/exemplo",
    "organization": {"title": "BNDES"},
    "license_title": "ODbL",
    "metadata_modified": "2026-12-01T00:00:00",
    "tags": [{"name": "a"}],
    "resources": [
        {
            "id": "r1",
            "name": "CSV",
            "format": "CSV",
            "url": "",
            "description": None,
            "size": RESOURCE_SIZE,
            "last_modified": None,
        },
    ],
}


def test_validation_errors() -> None:
    """Reject bad query records, text values and page numbers before HTTP."""
    for bad, field, rule in [
        ("nope", "query", "bndes.R1"),
        (bndes.BndesDatasetSearchQuery(query=123), "query", "bndes.R1"),  # type: ignore[arg-type]
        (bndes.BndesDatasetSearchQuery(query="ok\ud800"), "query", "bndes.R1"),
        (bndes.BndesDatasetSearchQuery(query="", page=1), "query", "bndes.R1"),
        (bndes.BndesDatasetSearchQuery(query="x" * 257), "query", "bndes.R1"),
        (bndes.BndesDatasetSearchQuery(query="ok", page=True), "page", "bndes.R1"),
        (bndes.BndesDatasetSearchQuery(query="ok", page=0), "page", "bndes.R1"),
        (bndes.BndesDatasetSearchQuery(query="ok", page=450359962737050), "page", "bndes.R1"),
    ]:
        with pytest.raises(BrasilInterfaceApiError) as exc:
            bndes.search_datasets(bad)  # type: ignore[arg-type]
        assert (exc.value.kind, exc.value.field, exc.value.rule) == (
            ApiErrorKind.INVALID_ARGUMENT,
            field,
            rule,
        )

    with pytest.raises(BrasilInterfaceApiError) as exc:
        bndes.get_dataset("bad\ud800")
    assert (exc.value.kind, exc.value.field, exc.value.rule) == (
        ApiErrorKind.INVALID_INPUT,
        "name",
        "C-NORM-1",
    )


def test_upstream_and_success_shapes(serve: Callable[[list[Answer]], tuple[str, Any]]) -> None:
    """Parse valid dataset payloads and reject malformed search responses."""
    url, _rec = serve([Answer(200, json.dumps({"success": True, "result": DATASET}))])
    ds = bndes.get_dataset("exemplo", base_url=url)
    assert ds is not None
    assert ds.resources[0].size == RESOURCE_SIZE
    assert ds.resources[0].resource_link is None

    bad_search = [
        json.dumps({"success": False, "result": {}}),
        json.dumps({"success": True, "result": {"count": True, "results": []}}),
        json.dumps({"success": True, "result": {"count": -1, "results": []}}),
        json.dumps({"success": True, "result": {"count": 1, "results": [{**SUMMARY, "notes": 1}]}}),
        json.dumps(
            {"success": True, "result": {"count": 1, "results": [{**SUMMARY, "organization": 1}]}},
        ),
    ]
    for body in bad_search:
        url, _rec = serve([Answer(200, body)])
        with pytest.raises(BrasilInterfaceApiError) as exc:
            bndes.search_datasets(bndes.BndesDatasetSearchQuery(query="x"), base_url=url)
        assert exc.value.kind is ApiErrorKind.UPSTREAM
