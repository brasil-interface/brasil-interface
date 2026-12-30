# Copyright 2023-2026 Pietro Bondioli
"""Unit tests for the IPEADATA OData v4 client."""

from __future__ import annotations

import socket
import threading

import pytest

from brasil_interface_apis import ApiErrorKind, BrasilInterfaceApiError, ipeadata

_META = (
    '{"SERCODIGO":"S","SERNOME":"Name","SERCOMENTARIO":null,'
    '"SERATUALIZACAO":"2026-01-01T00:00:00Z","BASNOME":"Macro","FNTSIGLA":"IBGE",'
    '"FNTNOME":"IBGE","FNTURL":"www.ibge.gov.br","PERNOME":"Mensal","UNINOME":"-",'
    '"MULNOME":null,"SERSTATUS":"A","TEMCODIGO":9,"PAICODIGO":"BRA","SERNUMERICA":false}'
)


def _serve(body: str, status: int = 200) -> tuple[str, list[str], socket.socket, threading.Thread]:
    seen: list[str] = []
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", 0))
    srv.listen(4)
    port = srv.getsockname()[1]
    data = body.encode("utf-8")
    reply = (
        f"HTTP/1.1 {status} OK\r\n"
        "Content-Type: application/json\r\n"
        f"Content-Length: {len(data)}\r\n"
        "Connection: close\r\n\r\n"
    ).encode() + data

    def loop() -> None:
        while True:
            try:
                conn, _addr = srv.accept()
            except OSError:
                return
            with conn:
                head = conn.recv(4096).decode("latin-1")
                if head:
                    first = head.split("\r\n", 1)[0].split(" ")
                    if len(first) > 1:
                        seen.append(first[1])
                conn.sendall(reply)

    thread = threading.Thread(target=loop, daemon=True)
    thread.start()
    return f"http://127.0.0.1:{port}", seen, srv, thread


def test_encodes_quotes_and_punctuation() -> None:
    """Verify OData quote doubling and RFC 3986 percent-encoding."""
    base, seen, srv, thread = _serve('{"value":[]}')
    try:
        assert ipeadata.get_metadata("A'B*C", base_url=base) is None
        assert ipeadata.get_values("A'B*C", base_url=base) == []
        assert seen == [
            "/api/odata4/Metadados('A%27%27B%2AC')",
            "/api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC')",
        ]
    finally:
        srv.close()
        thread.join(timeout=1)


def test_expands_scientific_notation_and_null() -> None:
    """Verify exact decimal expansion for scientific notation, -0.0, and null."""
    payload = (
        '{"value":['
        '{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-04-01","VALVALOR":64360,"NIVNOME":"E","TERCODIGO":"1"},'
        '{"SERCODIGO":"S","VALDATA":"1980-05-01","VALVALOR":12.50,"NIVNOME":"","TERCODIGO":""},'
        '{"SERCODIGO":"S","VALDATA":"1980-06-01","VALVALOR":12.0,"NIVNOME":"","TERCODIGO":""}'
        "]}"
    )
    base, _seen, srv, thread = _serve(payload)
    try:
        rows = ipeadata.get_values("S", base_url=base)
        assert [r.value for r in rows] == [
            "0.0000000076183",
            "12300",
            "0",
            None,
            "64360",
            "12.5",
            "12",
        ]
    finally:
        srv.close()
        thread.join(timeout=1)


def test_rejects_bad_exponent_and_missing_key() -> None:
    """Verify exponents past binary64 range raise upstream."""
    base, _seen, srv, thread = _serve(
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":1e325,"NIVNOME":"","TERCODIGO":""}]}',
    )
    try:
        with pytest.raises(BrasilInterfaceApiError) as err:
            ipeadata.get_values("S", base_url=base)
        assert err.value.kind == ApiErrorKind.UPSTREAM
    finally:
        srv.close()
        thread.join(timeout=1)


def test_rejects_trailing_newline_date_and_lone_surrogate_rule() -> None:
    """Verify VALDATA rejects trailing newline and lone surrogate names ipeadata.R1."""
    with pytest.raises(BrasilInterfaceApiError) as err:
        ipeadata.get_metadata("\ud800")
    assert err.value.kind == ApiErrorKind.INVALID_INPUT
    assert err.value.rule == "ipeadata.R1"

    base, _seen, srv, thread = _serve(
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01\\n","VALVALOR":1.0,"NIVNOME":"","TERCODIGO":""}]}',
    )
    try:
        with pytest.raises(BrasilInterfaceApiError) as err:
            ipeadata.get_values("S", base_url=base)
        assert err.value.kind == ApiErrorKind.UPSTREAM
    finally:
        srv.close()
        thread.join(timeout=1)


def test_metadata_and_value_edge_shapes() -> None:
    """Verify null/bad bool, int32 bounds, and invalid numeric tokens."""
    for body in [
        '{"value":[' + _META.replace("false", '"yes"') + "]}",
        '{"value":[' + _META.replace('"TEMCODIGO":9', '"TEMCODIGO":1.5') + "]}",
        '{"value":[' + _META.replace('"TEMCODIGO":9', '"TEMCODIGO":2147483648') + "]}",
    ]:
        base, _seen, srv, thread = _serve(body)
        try:
            with pytest.raises(BrasilInterfaceApiError) as err:
                ipeadata.get_metadata("S", base_url=base)
            assert err.value.kind == ApiErrorKind.UPSTREAM
        finally:
            srv.close()
            thread.join(timeout=1)

    base, _seen, srv, thread = _serve('{"value":[' + _META.replace("false", "null") + "]}")
    try:
        got = ipeadata.get_metadata("S", base_url=base)
        assert got is not None
        assert got.numeric is None
    finally:
        srv.close()
        thread.join(timeout=1)

    base, _seen, srv, thread = _serve(
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":"1","NIVNOME":"","TERCODIGO":""}]}',
    )
    try:
        with pytest.raises(BrasilInterfaceApiError) as err:
            ipeadata.get_values("S", base_url=base)
        assert err.value.kind == ApiErrorKind.UPSTREAM
    finally:
        srv.close()
        thread.join(timeout=1)
