# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for the IPEADATA OData v4 client."""

from __future__ import annotations

import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest

from brasil_interface_apis import ApiErrorKind, BrasilInterfaceApiError, ipeadata


def _serve(body: str, status: int = 200) -> tuple[str, list[str], HTTPServer]:
    seen: list[str] = []

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            seen.append(self.path)
            data = body.encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, format: str, *args: object) -> None:
            del format, args

    server = HTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return f"http://127.0.0.1:{server.server_port}", seen, server


def test_encodes_quotes_and_punctuation() -> None:
    base, seen, server = _serve('{"value":[]}')
    try:
        assert ipeadata.get_metadata("A'B*C", base_url=base) is None
        assert ipeadata.get_values("A'B*C", base_url=base) == []
        assert seen == [
            "/api/odata4/Metadados('A%27%27B%2AC')",
            "/api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC')",
        ]
    finally:
        server.shutdown()
        server.server_close()


def test_expands_scientific_notation_and_null() -> None:
    payload = (
        '{"value":['
        '{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""}'
        "]}"
    )
    base, _seen, server = _serve(payload)
    try:
        rows = ipeadata.get_values("S", base_url=base)
        assert [r.value for r in rows] == ["0.0000000076183", "12300", "0", None]
    finally:
        server.shutdown()
        server.server_close()


def test_rejects_bad_exponent_and_missing_key() -> None:
    base, _seen, server = _serve(
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":1e325,"NIVNOME":"","TERCODIGO":""}]}'
    )
    try:
        with pytest.raises(BrasilInterfaceApiError) as err:
            ipeadata.get_values("S", base_url=base)
        assert err.value.kind == ApiErrorKind.UPSTREAM
    finally:
        server.shutdown()
        server.server_close()
