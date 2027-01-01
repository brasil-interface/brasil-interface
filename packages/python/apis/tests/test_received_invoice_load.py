# Copyright 2023-2026 Pietro Bondioli
"""How the certificate and the key of receivedInvoice get to the TLS, when things go wrong."""

import multiprocessing
import os
import re
import signal
import ssl
import threading
import time
from collections.abc import Callable
from pathlib import Path
from typing import Any, Final, NoReturn

import pytest
from cryptography.hazmat.primitives.serialization import BestAvailableEncryption

from brasil_interface_apis.errors import BrasilInterfaceApiError
from tests.received_invoice_support import (
    MIDDLE,
    PEMS,
    SERVER_ROOT,
    FakeServer,
    call,
    check_error,
    refused,
)

LIST: Final[dict[str, Any]] = {"fn": "listSince"}
MODULE: Final = "brasil_interface_apis._received_invoice_tls"
NETWORK: Final = {"kind": "network", "rule": "C-ERR-2", "field": None}
CLOSED: Final = "https://127.0.0.1:1/"
"""Nothing listens there."""
LIFE: Final = 4


def _open_now() -> tuple[int, int]:
    """Count the threads and the open files."""
    return threading.active_count(), len(list(Path("/dev/fd").iterdir()))


def _exit_code_of(run: Callable[[], None]) -> int | None:
    """Run a function in a new process, for what must not happen to the one of the tests."""
    process = multiprocessing.get_context("spawn").Process(target=run)
    process.start()
    process.join(30)
    process.kill()
    process.join()
    return process.exitcode


def test_a_root_that_only_the_tls_refuses() -> None:
    """Cryptography reads a name with a bad type of text, and OpenSSL does not (R1)."""
    der = bytearray(ssl.PEM_cert_to_DER_cert(SERVER_ROOT.pem))
    for found in re.finditer(b"\x0c.Invented Server CA", bytes(der), re.DOTALL):
        der[found.start()] ^= 0x40
    options = {"serverCaPem": ssl.DER_cert_to_PEM_cert(bytes(der))}
    rule = {"kind": "invalid_argument", "rule": "receivedInvoice.R1", "field": "serverCaPem"}
    # It comes before the fields of the request.
    case = {**LIST, "request": {"taxId": "bad"}, "options": options}
    check_error(refused(lambda: call(case, CLOSED)), rule)


def test_a_server_that_asks_for_the_certificate_late(tax_authority: FakeServer) -> None:
    """TLS 1.3 lets it ask after the request."""
    tax_authority.tls.post_handshake_auth = True
    call(LIST, tax_authority.base_url)
    assert [seen.client for seen in tax_authority.seen] == ["EMPRESA INVENTADA:12ABC34501DE35"]


@pytest.mark.parametrize("nth", [1, 2, 3])
def test_no_thread_is_network(monkeypatch: pytest.MonkeyPatch, nth: int) -> None:
    """One loads, and two write to the pipes. No pipe stays open (C-ERR-6)."""
    before = _open_now()
    left = [nth]
    real = threading.Thread.start

    def start(thread: threading.Thread) -> None:
        """Fail as a process with too many threads does."""
        left[0] -= 1
        if left[0] == 0:
            msg = "can't start new thread"
            raise RuntimeError(msg)
        real(thread)

    monkeypatch.setattr(threading.Thread, "start", start)
    check_error(refused(lambda: call(LIST, CLOSED)), NETWORK)
    assert left == [0]
    assert _open_now() == before


def call_an_old_server() -> None:
    """Call it in a process that read the settings of OpenSSL at its start."""
    request = {"certificatePem": os.environ["CHAIN"], "privateKeyPem": os.environ["KEY"]}
    case = {**LIST, "request": request, "options": {"serverCaPem": os.environ["ROOT"]}}
    check_error(refused(lambda: call(case, os.environ["ADDRESS"])), NETWORK)


def test_no_older_tls_whatever_the_machine_allows(
    tax_authority: FakeServer,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """TLS 1.2 or later (receivedInvoice.R1)."""
    config = tmp_path / "openssl.cnf"
    config.write_text(
        "openssl_conf = a\n[a]\nssl_conf = b\n[b]\nsystem_default = c\n"
        "[c]\nMinProtocol = TLSv1\nCipherString = ALL:@SECLEVEL=0\n",
    )
    monkeypatch.setenv("OPENSSL_CONF", str(config))
    tax_authority.tls.set_ciphers("ALL:@SECLEVEL=0")
    tax_authority.tls.minimum_version = ssl.TLSVersion.MINIMUM_SUPPORTED
    with pytest.warns(DeprecationWarning, match="TLSv1"):
        tax_authority.tls.maximum_version = ssl.TLSVersion.TLSv1_1
    monkeypatch.setenv("ADDRESS", tax_authority.base_url)
    monkeypatch.setenv("ROOT", SERVER_ROOT.pem)
    monkeypatch.setenv("CHAIN", PEMS["company"] + MIDDLE.pem)
    monkeypatch.setenv("KEY", PEMS["companyKey"])
    assert _exit_code_of(call_an_old_server) == 0
    assert tax_authority.seen == []


class _StopError(Exception):
    """What the signal handler raises."""


def test_a_signal_handler_that_raises_leaves_no_pipe(monkeypatch: pytest.MonkeyPatch) -> None:
    """It may run between any two steps of the main thread, as right after a pipe is made."""
    before = _open_now()
    real = os.pipe

    def slow() -> tuple[int, int]:
        """Make a pipe, and give the signal time to come."""
        ends = real()
        time.sleep(0.2)
        return ends

    def stop(*_: object) -> NoReturn:
        """Raise, as a time limit or Ctrl-C does."""
        raise _StopError

    monkeypatch.setattr(os, "pipe", slow)
    old = signal.signal(signal.SIGALRM, stop)
    try:
        signal.setitimer(signal.ITIMER_REAL, 0.1)
        with pytest.raises(_StopError):
            call(LIST, CLOSED)
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, old)
    limit = time.monotonic() + 10
    while _open_now() != before and time.monotonic() < limit:
        time.sleep(0.01)
    assert _open_now() == before


def refuse_a_long_chain() -> None:
    """Have the TLS stop at the first certificate, where SIGPIPE kills, as in a command line."""
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    chain = {"certificatePem": PEMS["weak"] + MIDDLE.pem * 300, "privateKeyPem": PEMS["weakKey"]}
    rule = {"kind": "invalid_argument", "rule": "receivedInvoice.R2", "field": "certificatePem"}
    check_error(refused(lambda: call({**LIST, "request": chain}, CLOSED)), rule)


def test_a_refused_chain_does_not_kill_the_process() -> None:
    """The rest of the chain is read, so no write fails."""
    assert _exit_code_of(refuse_a_long_chain) == 0


def fork_in_a_load() -> None:
    """Fork in another thread while the pipes are open. The new process lives for LIFE seconds."""
    real: Any = ssl.SSLContext.load_cert_chain
    times: list[float] = []
    children: list[int] = []
    waited: list[bool] = []

    def fork() -> None:
        """Make a process that does nothing."""
        child = os.fork()
        if child == 0:
            time.sleep(LIFE)
            os._exit(0)
        children.append(child)

    def encrypt(password: bytes) -> object:
        """Start the encryption of the key, when the other thread wants to fork."""
        thread = threading.Thread(target=fork)
        thread.start()
        thread.join(0.3)
        waited.append(thread.is_alive())
        return BestAvailableEncryption(password)

    def load(*given: object) -> None:
        """Load, after the other thread had the time to fork."""
        thread = threading.Thread(target=fork)
        thread.start()
        thread.join(0.5)
        start = time.monotonic()
        real(*given)
        times.append(time.monotonic() - start)

    patch = pytest.MonkeyPatch()
    patch.setattr(ssl.SSLContext, "load_cert_chain", load)
    patch.setattr(f"{MODULE}.BestAvailableEncryption", encrypt)
    # Too long for a pipe, so one end is still written during the fork.
    case = {**LIST, "request": {"certificatePem": PEMS["company"] + MIDDLE.pem * 300}}
    for _ in range(2):  # the lock is free again after a fork
        try:
            call(case, CLOSED)
        except BrasilInterfaceApiError as error:
            check_error(error, NETWORK)
    assert [each < LIFE / 2 for each in times] == [True, True]
    assert waited == [True, True]  # else the new process may have a lock of OpenSSL
    while len(children) < len(times) + len(waited):
        time.sleep(0.01)
    for child in children:
        os.kill(child, signal.SIGKILL)
        os.waitpid(child, 0)


def test_a_fork_in_another_thread_does_not_hold_the_load() -> None:
    """A copy of the pipe in the new process would keep the reader waiting."""
    assert _exit_code_of(fork_in_a_load) == 0
