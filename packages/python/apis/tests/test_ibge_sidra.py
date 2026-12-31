# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for brasil_interface_apis.ibge_sidra."""

import json
import threading
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest

from brasil_interface_apis._json import record
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.ibge_sidra import SidraClassificationFilter, SidraQuery, query

HEADER = {
    "NC": "Nível Territorial (Código)",
    "NN": "Nível Territorial",
    "MC": "Unidade de Medida (Código)",
    "MN": "Unidade de Medida",
    "V": "Valor",
    "D1C": "Brasil (Código)",
    "D1N": "Brasil",
    "D2C": "Variável (Código)",
    "D2N": "Variável",
    "D3C": "Ano (Código)",
    "D3N": "Ano",
}

VALID = SidraQuery(
    table="1612",
    territory_level="1",
    territory="all",
    variable="214",
    period="2023",
)


def _serve(status: int, body: object) -> tuple[HTTPServer, str]:
    payload = (body if isinstance(body, str) else json.dumps(body)).encode("utf-8")

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            self.send_response(status)
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def log_request(self, code: int | str = "-", size: int | str = "-") -> None:
            _ = (code, size)

    server = HTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, f"http://127.0.0.1:{server.server_port}"


def test_validation_errors() -> None:
    """Reject non-SidraQuery inputs and invalid field/classification values."""
    with pytest.raises(BrasilInterfaceApiError) as err:
        query(None)  # type: ignore[arg-type]
    assert err.value.kind is ApiErrorKind.INVALID_ARGUMENT
    assert err.value.field == "query"
    assert record("ibgeSidra.query", SidraQuery, "bad") == "bad"  # type: ignore[comparison-overlap]

    cases = [
        (
            SidraQuery(
                table=123,  # type: ignore[arg-type]
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
            ),
            "table",
        ),
        (
            SidraQuery(
                table="\ud800",
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
            ),
            "table",
        ),
        (
            SidraQuery(
                table="1" * 257,
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
            ),
            "table",
        ),
        (
            SidraQuery(
                table="   ",
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
            ),
            "table",
        ),
        (
            SidraQuery(
                table="1612",
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
                classifications="bad",  # type: ignore[arg-type]
            ),
            "classifications",
        ),
        (
            SidraQuery(
                table="1612",
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
                classifications=[
                    SidraClassificationFilter(id=str(i), categories="all") for i in range(1, 12)
                ],
            ),
            "classifications",
        ),
        (
            SidraQuery(
                table="1612",
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
                classifications=["bad"],  # type: ignore[list-item]
            ),
            "classifications",
        ),
        (
            SidraQuery(
                table="1612",
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
                classifications=[SidraClassificationFilter(id="x", categories="all")],
            ),
            "id",
        ),
        (
            SidraQuery(
                table="1612",
                territory_level="1",
                territory="all",
                variable="214",
                period="2023",
                classifications=[SidraClassificationFilter(id="81", categories="x")],
            ),
            "categories",
        ),
    ]
    for bad, field in cases:
        with pytest.raises(BrasilInterfaceApiError) as exc:
            query(bad)
        assert exc.value.kind is ApiErrorKind.INVALID_ARGUMENT
        assert exc.value.field == field


@pytest.mark.parametrize(
    "body",
    [
        [],
        ["not-a-dict"],
        [{"NC": "bad", "V": "Valor"}],
        [{**HEADER, "D4N": 123}],
        [HEADER, "not-a-dict"],
        [HEADER, {**HEADER, "V": "abc"}],
        [HEADER, {**HEADER, "V": "a"}],
        [HEADER, {**HEADER, "V": "AB"}],
        [HEADER, {**HEADER, "NC": 1, "V": "1"}],
        [HEADER, {**HEADER, "MC": 1, "V": "1"}],
        [{**HEADER, "D4N": "Sexo"}, {**HEADER, "D4C": "4", "D4N": 9, "V": "1"}],
    ],
)
def test_bad_upstream_shapes(body: object) -> None:
    """Reject malformed SIDRA JSON payloads with upstream."""
    server, url = _serve(200, body)
    try:
        with pytest.raises(BrasilInterfaceApiError) as exc:
            query(VALID, base_url=url)
        assert exc.value.kind is ApiErrorKind.UPSTREAM
    finally:
        server.shutdown()
        server.server_close()


def test_multi_classifications_optional_none_and_404() -> None:
    """Return sorted D4+ classifications even without filters and map 404 to not_found."""
    hdr = {**HEADER, "D10N": "Dez", "D4N": "Sexo", "D5N": "Idade"}
    row = {
        **HEADER,
        "NC": "1",
        "NN": "Brasil",
        "MC": None,
        "MN": None,
        "V": "10.00",
        "D4C": "4",
        "D4N": "Homens",
        "D5C": "93070",
        "D5N": "0 a 4 anos",
        "D10C": "1",
        "D10N": "Um",
    }
    server, url = _serve(200, [hdr, row])
    try:
        rows = query(VALID, base_url=url)
        assert rows[0].unit_code is None
        assert [c.classification for c in rows[0].classifications] == ["Sexo", "Idade", "Dez"]
        assert rows[0].value == "10.00"
    finally:
        server.shutdown()
        server.server_close()

    s404, u404 = _serve(404, "missing")
    try:
        with pytest.raises(BrasilInterfaceApiError) as exc:
            query(VALID, base_url=u404)
        assert exc.value.kind is ApiErrorKind.NOT_FOUND
    finally:
        s404.shutdown()
        s404.server_close()


@dataclass(frozen=True, slots=True)
class _TagHolder:
    tags: list[str] | None = None


def test_json_record_list_non_list_and_non_record_union() -> None:
    """Exercise _json.record on non-list values and non-dataclass union lists."""
    raw = {
        "table": "1612",
        "territoryLevel": "1",
        "territory": "all",
        "variable": "214",
        "period": "2023",
        "classifications": "not-a-list",
    }
    parsed: object = record("ibgeSidra.query", SidraQuery, raw)
    assert isinstance(parsed, SidraQuery)
    assert parsed.classifications == "not-a-list"
    assert record("t", _TagHolder, {"tags": ["a"]}).tags == ["a"]
