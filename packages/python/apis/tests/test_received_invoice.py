# Copyright 2023-2026 Pietro Bondioli
"""receivedInvoice in Python alone: the wire, the TLS, the way of the key, and what stays hidden.

What every language must answer alike is in test_received_invoice_cases.py.
"""

import contextlib
import dataclasses
import ssl
import stat
import tempfile
import threading
import time
from collections.abc import Callable, Generator
from pathlib import Path
from typing import Any, Final, NoReturn

import pytest

from brasil_interface_apis.http import MEBIBYTE, Reply
from tests.received_invoice_support import (
    CASES,
    FUNCTIONS,
    HIDDEN,
    MIDDLE,
    PEMS,
    SERVER_ROOT,
    FakeServer,
    Issued,
    call,
    check_error,
    issue,
    refused,
    reply_of,
    request_of,
)
from tests.support import MAX_SECONDS, Answer

LIST: Final[dict[str, Any]] = {"fn": "listSince"}
NETWORK: Final = {"kind": "network", "rule": "C-ERR-2", "field": None}
TIMEOUT: Final = {"kind": "timeout", "rule": "C-ERR-2", "field": None}
HEAD: Final = b"HTTP/1.1 200 OK\r\n"
MODULE: Final = "brasil_interface_apis._received_invoice_tls"


@contextlib.contextmanager
def server_with(folder: Path, own: Issued) -> Generator[FakeServer]:
    """Run a tax authority with another certificate."""
    with FakeServer(folder, own) as server:
        threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()
        yield server
        server.shutdown()


# ---- the TLS


@pytest.mark.parametrize(
    ("root", "host"),
    [(issue("Another CA"), "127.0.0.1"), (SERVER_ROOT, "127.0.0.2")],
    ids=["another root", "another host"],
)
def test_checks_the_certificate_of_the_server(tmp_path: Path, root: Issued, host: str) -> None:
    """A server of another root or host gets no request (receivedInvoice.R1)."""
    with server_with(tmp_path, issue(host, root, host)) as server:
        check_error(refused(lambda: call(LIST, server.base_url)), NETWORK)
        assert server.seen == []


def _roots_of(monkeypatch: pytest.MonkeyPatch, options: dict[str, Any]) -> list[bytes]:
    """Return the roots a call trusts. Nothing is sent: `send` is another one here."""
    found: list[bytes] = []

    def record(*given: object) -> Reply:
        """Keep the roots, and answer 137."""
        tls = given[-1]
        assert isinstance(tls, ssl.SSLContext)
        found.extend(tls.get_ca_certs(binary_form=True))
        return Reply(200, CASES["texts"]["empty"])

    monkeypatch.setattr("brasil_interface_apis._post.send", record)
    call({**LIST, "options": options}, None)
    return found


def test_trusts_the_platform_or_the_one_root(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """The real addresses use the roots of the platform, and the fake server its own (R1)."""
    platform = issue("Invented Platform CA")
    (tmp_path / "roots.pem").write_text(platform.pem)
    monkeypatch.setenv("SSL_CERT_FILE", str(tmp_path / "roots.pem"))
    monkeypatch.delenv("NIX_SSL_CERT_FILE", raising=False)  # the OpenSSL of Nix reads it first
    monkeypatch.setenv("SSL_CERT_DIR", str(tmp_path / "none"))
    fake = {"baseUrl": "https://127.0.0.1:8443/", "serverCaPem": SERVER_ROOT.pem}
    der = [ssl.PEM_cert_to_DER_cert(each.pem) for each in (platform, SERVER_ROOT)]
    assert _roots_of(monkeypatch, {}) == [der[0]]
    assert _roots_of(monkeypatch, fake) == [der[1]]


# ---- the wire


def test_a_closed_connection_is_network_with_one_request(tax_authority: FakeServer) -> None:
    """Nothing is retried (receivedInvoice.R4)."""
    tax_authority.stream = lambda _write: None
    check_error(refused(lambda: call(LIST, tax_authority.base_url)), NETWORK)
    assert len(tax_authority.seen) == 1


def test_a_reply_cut_short_does_not_stay_in_the_error(tax_authority: FakeServer) -> None:
    """The error of http.client holds what came, so it is no cause (receivedInvoice.R10)."""
    body = CASES["texts"]["empty"].encode()

    def cut(write: Callable[[bytes], object]) -> None:
        """Say that there is more, and close."""
        write(HEAD + b"Content-Length: 99999\r\n\r\n" + body)

    tax_authority.stream = cut
    check_error(refused(lambda: call(LIST, tax_authority.base_url)), NETWORK)


def test_a_reply_that_is_not_utf_8_is_upstream(tax_authority: FakeServer) -> None:
    """Its error holds no part of the reply (receivedInvoice.R10)."""
    body = CASES["texts"]["empty"].encode()
    tax_authority.reply = Answer(body=body.replace(b"motive", b"motive \xff"))
    expected = {"kind": "upstream", "rule": "C-ERR-2", "field": None}
    check_error(refused(lambda: call(LIST, tax_authority.base_url)), expected)


def test_stops_reading_at_the_limit(tax_authority: FakeServer) -> None:
    """A reply with no end is read up to 16 MiB, not to its end or the time limit (R4)."""
    sent: list[int] = []

    def endless(write: Callable[[bytes], object]) -> None:
        """Write until the client leaves, or for 64 MiB."""
        write(HEAD + b"Transfer-Encoding: chunked\r\n\r\n")
        for _ in range(64):
            write(b"100000\r\n" + b" " * MEBIBYTE + b"\r\n")
            sent.append(MEBIBYTE)

    tax_authority.stream = endless
    expected = {"kind": "upstream", "rule": "C-ERR-2", "field": None}
    check_error(refused(lambda: call(LIST, tax_authority.base_url)), expected)
    assert sum(sent) < 32 * MEBIBYTE  # what the sockets hold comes on top of the 16


@pytest.mark.parametrize(("size", "kind"), [(256, "other"), (257, "unreadable")])
def test_a_long_namespace_is_not_read(tax_authority: FakeServer, size: int, kind: str) -> None:
    """Expat copies it into the name of each element: a small text would take minutes (R5)."""
    text = f"<a xmlns='{'x' * size}'/>"
    tax_authority.reply = reply_of({"text": "page", "documents": [{"text": text}]})
    page: Any = call(LIST, tax_authority.base_url)
    assert [(each.type, each.xml) for each in page.documents] == [(kind, text)]


@pytest.mark.parametrize("first", [b"", HEAD + b"Content-Length: 1000\r\n\r\n"])
def test_the_time_limit_is_for_the_whole_reply(tax_authority: FakeServer, first: bytes) -> None:
    """A server that says nothing, or a byte now and then, is a timeout, with one request (R4)."""
    done = threading.Event()

    def slowly(write: Callable[[bytes], object]) -> None:
        """Write a byte each 50 ms, when there is a start."""
        write(first)
        while not done.wait(0.05):
            write(b" " if first else b"")

    tax_authority.stream = slowly
    start = time.monotonic()
    check_error(refused(lambda: call(LIST, tax_authority.base_url, {"timeout": 0.5})), TIMEOUT)
    done.set()
    assert time.monotonic() - start < MAX_SECONDS
    assert len(tax_authority.seen) == 1


def test_sends_the_user_agent_and_takes_no_proxy(
    tax_authority: FakeServer,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """The connection goes straight to the address (receivedInvoice.R1)."""
    monkeypatch.setenv("HTTPS_PROXY", "http://127.0.0.1:9")
    monkeypatch.setenv("https_proxy", "http://127.0.0.1:9")
    call(LIST, tax_authority.base_url, {"user_agent": "invented"})
    [seen] = tax_authority.seen
    assert (seen.headers["user-agent"], seen.headers["accept"]) == ("invented", "text/xml")


# ---- the way of the key (R2, R10)


def test_writes_no_file(
    tax_authority: FakeServer,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """The key goes by a pipe, and the secrets of the TLS go nowhere (receivedInvoice.R10)."""

    def refuse(*_: object) -> NoReturn:
        """Fail the test."""
        pytest.fail("a temporary folder")

    monkeypatch.setattr(tempfile, "TemporaryDirectory", refuse)
    monkeypatch.setenv("SSLKEYLOGFILE", str(tmp_path / "log"))
    call(LIST, tax_authority.base_url)
    assert len(tax_authority.seen) == 1
    assert not (tmp_path / "log").exists()


type Load = Callable[..., None]


def _spy(monkeypatch: pytest.MonkeyPatch, spy: Callable[[Load, list[Any]], None]) -> None:
    """Put `spy` where the TLS loads the certificate and the key."""
    real: Any = ssl.SSLContext.load_cert_chain

    def load(*given: object) -> None:
        """Run the spy."""
        spy(real, list(given))

    monkeypatch.setattr(ssl.SSLContext, "load_cert_chain", load)


@pytest.mark.parametrize("good", [True, False])
def test_a_platform_without_pipes_gets_a_private_file(
    tax_authority: FakeServer,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    *,
    good: bool,
) -> None:
    """Only this user can read it, the key in it is locked, and it is gone, also on a failure."""
    folder = tmp_path / "temporary"
    folder.mkdir()
    monkeypatch.setattr(f"{MODULE}._FDS", str(tmp_path / "none"))
    monkeypatch.setattr(tempfile, "tempdir", str(folder))
    modes: list[tuple[int, int]] = []

    def look(real: Load, given: list[Any]) -> None:
        """Look at the two files, then load them or fail."""
        paths = [Path(each) for each in given[1:3]]
        modes.extend(
            (stat.S_IMODE(path.parent.stat().st_mode), stat.S_IMODE(path.stat().st_mode))
            for path in paths
        )
        assert [folder in path.parents for path in paths] == [True, True]
        assert paths[1].read_text().startswith("-----BEGIN ENCRYPTED PRIVATE KEY-----")
        if not good:
            raise ssl.SSLError
        real(*given)

    # tax_authority loaded its own certificate before this.
    _spy(monkeypatch, look)
    if good:
        call(LIST, tax_authority.base_url)
    else:
        rule = {"kind": "invalid_argument", "rule": "receivedInvoice.R2", "field": "certificatePem"}
        check_error(refused(lambda: call(LIST, tax_authority.base_url)), rule)
    assert modes == [(0o700, 0o600)] * 2
    assert list(folder.iterdir()) == []
    assert len(tax_authority.seen) == int(good)


def test_no_room_for_a_pipe_or_a_file_is_network(
    tax_authority: FakeServer,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Only the error of the package leaves a function (C-ERR-6)."""

    def full() -> NoReturn:
        """Fail as a process with too many open files does."""
        raise OSError

    monkeypatch.setattr(f"{MODULE}.os.pipe", full)
    check_error(refused(lambda: call(LIST, tax_authority.base_url)), NETWORK)
    assert tax_authority.seen == []


def _leave_early(_real: Load, given: list[Any]) -> None:
    """Read a little of the chain and refuse it, as the TLS does with a certificate too weak."""
    with Path(given[1]).open("rb", buffering=0) as chain:
        chain.read(10)
    raise ssl.SSLError


def test_a_chain_longer_than_a_pipe(monkeypatch: pytest.MonkeyPatch) -> None:
    """The TLS reads it while it is written, or stops early, and no thread or pipe stays."""
    chain = {"certificatePem": PEMS["company"] + MIDDLE.pem * 300}
    case = {**LIST, "request": chain}
    options = {"base_url": "https://127.0.0.1:8443/", "server_ca_pem": SERVER_ROOT.pem}
    before = (threading.active_count(), len(list(Path("/dev/fd").iterdir())))

    def send(*_: object) -> Reply:
        """Answer 137, with no request."""
        return Reply(200, CASES["texts"]["empty"])

    monkeypatch.setattr("brasil_interface_apis._post.send", send)
    call(case, None, options)
    _spy(monkeypatch, _leave_early)
    rule = {"kind": "invalid_argument", "rule": "receivedInvoice.R2", "field": "certificatePem"}
    check_error(refused(lambda: call(case, None, options)), rule)
    assert (threading.active_count(), len(list(Path("/dev/fd").iterdir()))) == before


@pytest.mark.parametrize("field", ["certificatePem", "privateKeyPem"])
def test_refuses_pem_that_is_not_text(tax_authority: FakeServer, field: str) -> None:
    """The readers themselves would take bytes (receivedInvoice.R2)."""
    pem = PEMS[{"certificatePem": "company", "privateKeyPem": "companyKey"}[field]].encode()
    case = {**LIST, "request": {field: pem}}
    rule = {"kind": "invalid_argument", "rule": "receivedInvoice.R2", "field": field}
    check_error(refused(lambda: call(case, tax_authority.base_url)), rule)
    assert tax_authority.seen == []


# ---- the types


@pytest.mark.parametrize("fn", FUNCTIONS)
def test_a_request_shows_nothing_secret(fn: str) -> None:
    """Its printed form has no key, certificate or taxpayer (receivedInvoice.R10)."""
    shown = repr(request_of(fn)) + str(request_of(fn))
    assert [secret for secret in HIDDEN if secret in shown] == []


@pytest.mark.parametrize("fn", FUNCTIONS)
def test_wants_the_request_of_the_function(tax_authority: FakeServer, fn: str) -> None:
    """Another object, or the request of another function, is no request (receivedInvoice.R3)."""
    wrong = {"kind": "invalid_argument", "rule": "receivedInvoice.R3", "field": "request"}
    options = {"base_url": tax_authority.base_url, "server_ca_pem": SERVER_ROOT.pem}
    good = request_of(fn)
    others = [request_of(name) for name in FUNCTIONS if name != fn]
    given: list[object] = ["text", 1, dataclasses.asdict(good), *others]
    for request in given:
        # A dict of the caller shows its own values.
        error = refused(lambda own=request: FUNCTIONS[fn][0](own, **options), frames=False)
        check_error(error, wrong)
    assert tax_authority.seen == []


def test_an_unknown_field_or_option_is_an_error_of_python() -> None:
    """A wrong name never reads from 0 (receivedInvoice.R3, C-OPT-1)."""
    with pytest.raises(TypeError):
        request_of("listSince", {"afterNSU": "1"})
    with pytest.raises(TypeError):
        call(LIST, None, {"verify": False})


def test_an_nsu_of_many_digits_is_another_one(tax_authority: FakeServer) -> None:
    """int() refuses more than 4300 digits (receivedInvoice.R6)."""
    recipe = {"text": "page", "documents": [{"text": "invoiceSummary", "nsu": "7" * 5000}]}
    tax_authority.reply = reply_of(recipe)
    case = {"fn": "getByNsu"}
    expected = {"kind": "upstream", "rule": "receivedInvoice.R6", "field": None}
    check_error(refused(lambda: call(case, tax_authority.base_url)), expected)
