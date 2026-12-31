# Copyright 2023-2026 Pietro Bondioli
"""The company's certificate and key, and the TLS that shows them (receivedInvoice.R1, R2, R10)."""

import contextlib
import os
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

from brasil_interface_apis.errors import BrasilInterfaceApiError, bad_argument

_RULE: Final = "receivedInvoice.R2"
_FDS: Final = "/dev/fd"


def _read_or[T](refusal: BrasilInterfaceApiError, read: Callable[[], T]) -> T:
    """Return what `read` gives, or raise the refusal alone: the first error may quote the text."""
    with contextlib.suppress(ValueError, TypeError, UnsupportedAlgorithm, ssl.SSLError):
        return read()
    raise refusal


def _bytes_of(pem: object) -> bytes:
    """Return the bytes of a PEM text. The readers would also take bytes."""
    if not isinstance(pem, str):
        msg = "not text"
        raise TypeError(msg)
    return pem.encode()


def server_ca_of(fn: str, pem: object) -> str:
    """Return the roots of the fake server, or raise invalid_argument (receivedInvoice.R1)."""
    what = "serverCaPem must be a certificate in PEM"
    return _read_or(
        bad_argument(fn, "serverCaPem", "receivedInvoice.R1", what),
        lambda: _pem_of(x509.load_pem_x509_certificates(_bytes_of(pem))).decode(),
    )


def certificates_of(fn: str, pem: object) -> list[x509.Certificate]:
    """Return the certificates, the one of the company first, or raise invalid_argument."""

    def read() -> list[x509.Certificate]:
        """Read them all, and the key of the first: cryptography reads that one only when asked."""
        found = x509.load_pem_x509_certificates(_bytes_of(pem))
        found[0].public_key()
        return found

    what = "certificatePem must be certificates in PEM"
    return _read_or(bad_argument(fn, "certificatePem", _RULE, what), read)


def private_key_of(fn: str, pem: object) -> PrivateKeyTypes:
    """Return the key, or raise invalid_argument for one that is encrypted or cannot be read."""
    what = "privateKeyPem must be a key in PEM, not encrypted"
    return _read_or(
        bad_argument(fn, "privateKeyPem", _RULE, what),
        lambda: load_pem_private_key(_bytes_of(pem), None),
    )


def _pem_of(certificates: list[x509.Certificate]) -> bytes:
    """Return the certificates in PEM, with no text around them."""
    return b"".join(each.public_bytes(Encoding.PEM) for each in certificates)


def _feed(end: int, content: bytes) -> None:
    """Write to a pipe and close it. The reader may stop early, at a certificate it refuses."""
    with contextlib.suppress(BrokenPipeError), os.fdopen(end, "wb") as pipe:
        pipe.write(content)


@contextlib.contextmanager
def _path_of(content: bytes) -> Generator[str]:
    """Give a path to read this content from: Python loads a client certificate only by a path.

    It is a pipe, so nothing is written to a disk (receivedInvoice.R10). A platform with no
    /dev/fd, as Windows, gets a file only this user can read, removed right after.
    """
    if not Path(_FDS).is_dir():
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder, "pem")
            path.touch(0o600)
            path.write_bytes(content)
            yield str(path)
        return
    reader, writer = os.pipe()
    # In a thread: a long chain does not fit in the pipe, and would wait for the reader for ever.
    thread = threading.Thread(target=_feed, args=(writer, content), daemon=True)
    thread.start()
    try:
        yield f"{_FDS}/{reader}"
    finally:
        os.close(reader)
        thread.join()


def context_of(
    fn: str,
    certificates: list[x509.Certificate],
    key: PrivateKeyTypes,
    server_ca: str | None,
) -> ssl.SSLContext:
    """Return the TLS of the company, or raise invalid_argument when the key is of another one.

    It always checks the server: against `server_ca` alone, or what the platform trusts.
    """
    if certificates[0].public_key() != key.public_key():
        raise bad_argument(fn, "privateKeyPem", _RULE, "privateKeyPem is not of certificatePem")
    # Not create_default_context: that one writes the secrets of the TLS to SSLKEYLOGFILE (R10).
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    if server_ca is None:
        context.load_default_certs()
    else:
        context.load_verify_locations(cadata=server_ca)
    # A password for this one use: the key is never outside this process in the clear.
    password = secrets.token_hex(32)
    locked = key.private_bytes(
        Encoding.PEM,
        PrivateFormat.PKCS8,
        BestAvailableEncryption(password.encode()),
    )

    def load() -> None:
        """Give both to the TLS."""
        with _path_of(_pem_of(certificates)) as chain, _path_of(locked) as own:
            context.load_cert_chain(chain, own, password)

    # The two are a pair, so what the TLS can still refuse is the certificate, as one too weak.
    what = "certificatePem has a certificate that the TLS refuses"
    _read_or(bad_argument(fn, "certificatePem", _RULE, what), load)
    return context
