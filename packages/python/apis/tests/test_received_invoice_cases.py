# Copyright 2023-2026 Pietro Bondioli
"""The cases of receivedInvoice that every language must answer alike."""

import ssl
from typing import Any, Final

import pytest

from brasil_interface_apis.http import Client, Reply
from tests.received_invoice_support import (
    CASES,
    NEEDS,
    FakeServer,
    Seen,
    as_spec,
    call,
    check_error,
    refused,
    reply_of,
    returns_of,
)

type Json = dict[str, Any]


def _cases(name: str) -> list[Any]:
    """Return the cases Python can run, one test each."""
    return [
        pytest.param(case, id=case["id"])
        for case in CASES[name]
        if NEEDS.issuperset(case.get("needs", []))
    ]


REPLIES: Final = [
    pytest.param(case, fn, expected, id=f"{case['id']}-{fn}")
    for case in CASES["replies"]
    for fn, expected in case["expect"].items()
]


@pytest.mark.parametrize("case", _cases("arguments"))
def test_arguments(tax_authority: FakeServer, case: Json) -> None:
    """Bad arguments stop before any request, and good ones send this one (R2 to R4)."""
    expected = case["expect"]
    if "error" in expected:
        check_error(refused(lambda: call(case, tax_authority.base_url)), expected["error"])
        assert tax_authority.seen == []
        return
    call(case, tax_authority.base_url)
    wire = CASES["request"]
    [seen] = tax_authority.seen
    assert {name: seen.headers[name] for name in wire["headers"]} == wire["headers"]
    body = wire["body"].replace("{content}", expected["sends"])
    name = "EMPRESA INVENTADA:12ABC34501DE35"
    assert seen == Seen(wire["method"], wire["path"], seen.headers, body, name)


@pytest.mark.parametrize("case", _cases("addresses"))
def test_addresses(monkeypatch: pytest.MonkeyPatch, case: Json) -> None:
    """The address is one of a closed list (R1). Nothing is sent: `send` is another one here."""
    urls: list[str] = []

    def record(client: Client, path: str, *rest: object) -> Reply:
        """Keep the address, and answer 137."""
        urls.append(client.base_url + path)
        tls = rest[-1]
        assert isinstance(tls, ssl.SSLContext)
        assert tls.verify_mode is ssl.CERT_REQUIRED
        assert tls.check_hostname
        assert tls.minimum_version is ssl.TLSVersion.TLSv1_2
        return Reply(200, CASES["texts"]["empty"])

    monkeypatch.setattr("brasil_interface_apis._post.send", record)
    listed, expected = {**case, "fn": "listSince"}, case["expect"]
    if "error" in expected:
        check_error(refused(lambda: call(listed, None)), expected["error"])
    else:
        call(listed, None)
    assert urls == ([expected["url"]] if "url" in expected else [])


@pytest.mark.parametrize(("case", "fn", "expected"), REPLIES)
def test_replies(tax_authority: FakeServer, case: Json, fn: str, expected: Json) -> None:
    """Each reply gives this result or error, with one request (R4 to R10)."""
    reply = case["reply"]
    tax_authority.reply = reply_of(reply)
    case = {"fn": fn, "request": case.get("request", {})}
    if "error" in expected:
        check_error(refused(lambda: call(case, tax_authority.base_url)), expected["error"])
    else:
        got = as_spec(call(case, tax_authority.base_url))
        assert got == returns_of(expected["returns"], reply)
    assert len(tax_authority.seen) == 1
