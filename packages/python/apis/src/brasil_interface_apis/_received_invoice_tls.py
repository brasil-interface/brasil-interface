# Copyright 2023-2026 Pietro Bondioli
"""The company's certificate and key, and the TLS that shows them (receivedInvoice.R1, R2, R10)."""

import contextlib
import errno
import os
import re
import secrets
import ssl
import tempfile
import threading
from collections.abc import Callable, Generator
from pathlib import Path
from typing import Final

from cryptography import x509
from cryptography.exceptions import UnsupportedAlgorithm
from cryptography.hazmat.primitives.asymmetric.types import PrivateKeyTypes
from cryptography.hazmat.primitives.serialization import (
    BestAvailableEncryption,
    Encoding,
    PrivateFormat,
    load_pem_private_key,
)

from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError, bad_argument

_RULE: Final = "receivedInvoice.R2"
_FDS: Final = "/dev/fd"
_BLOCK: Final = re.compile(
    r"-----BEGIN ([A-Z0-9 ]+)-----(?:(?!-----BEGIN ).)*?-----END \1-----",
    re.DOTALL,
)
_UNREADABLE: Final = (
    ValueError,
    TypeError,
    UnsupportedAlgorithm,
    x509.InvalidVersion,
    ssl.SSLError,
)

# A process that forks while a pipe is open keeps the end that writes, and the reader waits for it.
# One that forks while OpenSSL works in another thread may have a lock of it that nobody opens.
_LOADING: Final = threading.Lock()
# Windows has no fork: there `dict` takes the three names and does nothing.
getattr(os, "register_at_fork", dict)(
    before=_LOADING.acquire,
    after_in_parent=_LOADING.release,
    after_in_child=_LOADING.release,
)


def _bytes_of(pem: object) -> bytes:
    """Return the bytes of a PEM text. The readers take bytes too, and skip an open block."""
    if not isinstance(pem, str):
        msg = "not text"
        raise TypeError(msg)
    if "-----BEGIN " in _BLOCK.sub(" ", pem):
        msg = "a block with no end"
        raise ValueError(msg)
    return pem.encode()


def _read[T](read: Callable[[bytes], T], pem: object) -> T | None:
    """Return what `read` gives, or None. Its error is dropped: it may quote the text."""
    with contextlib.suppress(*_UNREADABLE):
        return read(_bytes_of(pem))
    return None


def _tls() -> ssl.SSLContext:
    """Return a TLS that checks the server, with no root yet."""
    # Not create_default_context: that one writes the secrets of the TLS to SSLKEYLOGFILE (R10).
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    # A server may ask for the certificate only after it reads the path of the request.
    context.post_handshake_auth = True
    return context


def server_ca_of(fn: str, server_ca_pem: object) -> ssl.SSLContext:
    """Return a TLS that trusts these roots alone, or raise invalid_argument (R1)."""

    def read(pem: bytes) -> ssl.SSLContext:
        """Give the roots to the TLS, which may refuse what cryptography reads."""
        context = _tls()
        roots = _pem_of(x509.load_pem_x509_certificates(pem))
        context.load_verify_locations(cadata=roots.decode())
        return context

    context = _read(read, server_ca_pem)
    if context is None:
        what = "serverCaPem must be a certificate in PEM"
        raise bad_argument(fn, "serverCaPem", "receivedInvoice.R1", what)
    return context


def certificates_of(fn: str, pem: object) -> list[x509.Certificate]:
    """Return the certificates, the one of the company first, or raise invalid_argument."""

    def read(text: bytes) -> list[x509.Certificate]:
        """Read them all, and the key of the first: cryptography reads that one only when asked."""
        found = x509.load_pem_x509_certificates(text)
        found[0].public_key()
        return found

    certificates = _read(read, pem)
    # An error keeps this frame, some tools print the values in it, and this may be the key (R10).
    del pem
    if certificates is None:
        what = "certificatePem must be certificates in PEM"
        raise bad_argument(fn, "certificatePem", _RULE, what)
    return certificates


def private_key_of(fn: str, pem: object) -> PrivateKeyTypes:
    """Return the key, or raise invalid_argument for one that is encrypted or cannot be read."""
    key = _read(lambda text: load_pem_private_key(text, None), pem)
    del pem  # as in certificates_of
    if key is None:
        what = "privateKeyPem must be a key in PEM, not encrypted"
        raise bad_argument(fn, "privateKeyPem", _RULE, what)
    return key


def _pem_of(certificates: list[x509.Certificate]) -> bytes:
    """Return the certificates in PEM, with no text around them."""
    return b"".join(each.public_bytes(Encoding.PEM) for each in certificates)


def _feed(end: int, content: bytes) -> None:
    """Write to a pipe and close it."""
    with os.fdopen(end, "wb") as pipe:
        pipe.write(content)


def _has_paths_of_pipes() -> bool:
    """Return whether an open pipe has a path here. On Windows, and some BSD, it has none."""
    ends = os.pipe()
    try:
        return Path(_FDS, str(ends[0])).exists()
    finally:
        for end in ends:
            os.close(end)


@contextlib.contextmanager
def _pipe_of(content: bytes) -> Generator[str]:
    """Give the path of a pipe with this content, so nothing is on a disk (receivedInvoice.R10)."""
    reader, writer = os.pipe()
    with os.fdopen(reader, "rb") as rest:
        # In a thread: a long chain does not fit in the pipe, and would wait for ever.
        thread = threading.Thread(target=_feed, args=(writer, content), daemon=True)
        try:
            thread.start()
        except RuntimeError:
            os.close(writer)
            raise
        try:
            yield f"{_FDS}/{reader}"
        finally:
            # The TLS may stop early. To close a pipe that is still written can kill the process.
            rest.read()
            thread.join()


@contextlib.contextmanager
def _file_of(content: bytes) -> Generator[str]:
    """Give the path of a file that only this user can read, and remove it right after."""
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder, "pem")
        path.touch(0o600)
        path.write_bytes(content)
        yield str(path)


def _load(context: ssl.SSLContext, chain: bytes, key: PrivateKeyTypes) -> None:
    """Give both to the TLS. Python takes a client certificate only by a path."""
    # A password for this one use: the key is never outside this process in the clear.
    password = secrets.token_hex(32)
    with _LOADING:
        lock = BestAvailableEncryption(password.encode())
        locked = key.private_bytes(Encoding.PEM, PrivateFormat.PKCS8, lock)
        path_of = _pipe_of if _has_paths_of_pipes() else _file_of
        with path_of(chain) as first, path_of(locked) as second:
            context.load_cert_chain(first, second, password)


def context_of(
    fn: str,
    certificates: list[x509.Certificate],
    key: PrivateKeyTypes,
    server_ca: ssl.SSLContext | None,
) -> ssl.SSLContext:
    """Return the TLS of the company, or raise invalid_argument when the key is of another one.

    It always checks the server: against `server_ca` alone, or what the platform trusts.
    """
    if certificates[0].public_key() != key.public_key():
        raise bad_argument(fn, "privateKeyPem", _RULE, "privateKeyPem is not of certificatePem")
    context = server_ca
    if context is None:
        context = _tls()
        context.load_default_certs()
    # No thread, pipe or file can be made: no TLS (C-ERR-2, C-ERR-6).
    kind = ApiErrorKind.NETWORK
    failed = [BrasilInterfaceApiError(kind, fn, f"{fn}: {kind}", rule="C-ERR-2")]

    def load() -> None:
        """Load both, and say how it went."""
        with contextlib.suppress(RuntimeError):
            try:
                _load(context, _pem_of(certificates), key)
                failed.clear()
            except OSError as error:
                # Python gives ESPIPE for the error of a TLS that left a pipe before its end.
                if not isinstance(error, ssl.SSLError) and error.errno != errno.ESPIPE:
                    return
                # The two are a pair, so what the TLS can still refuse is the certificate.
                what = "certificatePem has a certificate that the TLS refuses"
                failed[:] = [bad_argument(fn, "certificatePem", _RULE, what)]

    # In a thread: a signal handler that raises stops only the wait here, and no pipe stays open.
    thread = threading.Thread(target=load, daemon=True)
    with contextlib.suppress(RuntimeError):
        thread.start()
        thread.join()
    if failed:
        raise failed[0]
    return context
