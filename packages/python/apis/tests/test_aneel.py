# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for aneel (CKAN v3 client)."""

import json
from typing import Any
from unittest.mock import patch

import pytest

from brasil_interface_apis import aneel
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.http import Reply


def _reply(status: int, body: object) -> Reply:
    text = body if isinstance(body, str) else json.dumps(body)
    return Reply(status=status, text=text)


def test_list_tariff_flags_validates_page_before_network() -> None:
    """Bad page values fail before any HTTP request."""
    with patch("brasil_interface_apis.aneel.get") as mock_get:
        for bad in (0, -1, 1_000_001, True, 1.5, "1"):
            with pytest.raises(BrasilInterfaceApiError) as exc:
                aneel.list_tariff_flags(bad)  # type: ignore[arg-type]
            assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
            assert exc.value.field == "page"
        mock_get.assert_not_called()


def test_search_datasets_validates_query_before_network() -> None:
    """Bad query record, text, or page fails before any HTTP request."""
    with patch("brasil_interface_apis.aneel.get") as mock_get:
        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.search_datasets("energia")  # type: ignore[arg-type]
        assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
        assert exc.value.field == "query"

        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.search_datasets(aneel.AneelDatasetSearchQuery(query=42))  # type: ignore[arg-type]
        assert exc.value.kind is ApiErrorKind.INVALID_INPUT
        assert exc.value.field == "query"

        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.search_datasets(aneel.AneelDatasetSearchQuery(query="x" * 257))
        assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
        assert exc.value.field == "query"

        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.search_datasets(aneel.AneelDatasetSearchQuery(query="   "))
        assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
        assert exc.value.field == "query"

        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.search_datasets(aneel.AneelDatasetSearchQuery(query="energia", page=0))
        assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
        assert exc.value.field == "page"

        mock_get.assert_not_called()


def test_list_tariff_flags_errors_and_envelope_checks() -> None:
    """404 maps to not_found; bad envelope/fields map to upstream."""
    with patch("brasil_interface_apis.aneel.get", return_value=_reply(404, {})):
        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.list_tariff_flags(1)
        assert exc.value.kind is ApiErrorKind.NOT_FOUND

    bad_bodies: list[Any] = [
        {"success": False, "result": {}},
        {"success": True, "result": {"total": -1, "records": []}},
        {"success": True, "result": {"total": True, "records": []}},
        {
            "success": True,
            "result": {
                "total": 1,
                "records": [
                    {
                        "_id": 1,
                        "DatGeracaoConjuntoDados": "2026-02-30",
                        "DatCompetencia": "2026-01-01",
                        "NomBandeiraAcionada": "Verde",
                        "VlrAdicionalBandeira": ",00",
                    },
                ],
            },
        },
    ]
    for body in bad_bodies:
        with patch("brasil_interface_apis.aneel.get", return_value=_reply(200, body)):
            with pytest.raises(BrasilInterfaceApiError) as exc:
                aneel.list_tariff_flags(1)
            assert exc.value.kind is ApiErrorKind.UPSTREAM


def test_search_datasets_errors_and_envelope_checks() -> None:
    """404 maps to not_found; bad dataset envelope/fields map to upstream."""
    with patch("brasil_interface_apis.aneel.get", return_value=_reply(404, {})):
        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.search_datasets(aneel.AneelDatasetSearchQuery(query="energia"))
        assert exc.value.kind is ApiErrorKind.NOT_FOUND

    bad_org = {
        "success": True,
        "result": {
            "count": 1,
            "results": [
                {
                    "id": "1",
                    "name": "a",
                    "title": "b",
                    "notes": None,
                    "organization": {"title": 5},
                    "num_resources": 0,
                    "metadata_modified": None,
                    "license_title": None,
                },
            ],
        },
    }
    with patch("brasil_interface_apis.aneel.get", return_value=_reply(200, bad_org)):
        with pytest.raises(BrasilInterfaceApiError) as exc:
            aneel.search_datasets(aneel.AneelDatasetSearchQuery(query="energia"))
        assert exc.value.kind is ApiErrorKind.UPSTREAM
