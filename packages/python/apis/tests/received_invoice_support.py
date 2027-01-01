# Copyright 2023-2026 Pietro Bondioli
"""An invented tax authority: certificates made in each run, and the cases every language shares.

How to read the cases is in `about`, at the top of spec/domains/receivedInvoice/cases.json.
"""

import base64
import contextlib
import dataclasses
import gzip
import ipaddress
import json
import re
import ssl
import traceback
from collections.abc import Callable
from datetime import UTC, datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Final, cast

from cryptography import x509
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from cryptography.hazmat.primitives.hashes import SHA256
from cryptography.hazmat.primitives.serialization import (
    BestAvailableEncryption,
    Encoding,
    NoEncryption,
    PrivateFormat,
)

from brasil_interface_apis import _received_invoice_tls, received_invoice
from brasil_interface_apis.errors import BrasilInterfaceApiError
from brasil_interface_apis.received_invoice import ReceivedInvoiceRequest
from tests.support import Answer, failure

type Json = dict[str, Any]

NEEDS: Final = {
    "nullRequest",
    "nullField",
    "wrongType",
    "anyEnvironment",
    "refusesWeakKey",
    "checksVersion",
}
"""What Python can pass. A name out of the signature is a TypeError of Python itself."""


def _load() -> Json:
    """Read the cases from the nearest folder that has them: mutmut runs from a copy."""
    name = "spec/domains/receivedInvoice/cases.json"
    found = next(p / name for p in Path(__file__).resolve().parents if (p / name).is_file())
    return cast("Json", json.loads(found.read_text()))


CASES: Final = _load()
FUNCTIONS: Final[dict[str, tuple[Callable[..., Any], type[Any]]]] = {
    "listSince": (received_invoice.list_since, received_invoice.ListSinceRequest),
    "getByNsu": (received_invoice.get_by_nsu, received_invoice.GetByNsuRequest),
    "getByKey": (received_invoice.get_by_key, received_invoice.GetByKeyRequest),
}


@dataclasses.dataclass(frozen=True)
class Issued:
    """A certificate with its key."""

    certificate: x509.Certificate
    key: ec.EllipticCurvePrivateKey | rsa.RSAPrivateKey

    @property
    def pem(self) -> str:
        """The certificate in PEM."""
        return self.certificate.public_bytes(Encoding.PEM).decode()

    def key_pem(self, password: bytes | None = None) -> str:
        """Return the key in PEM."""
        lock = NoEncryption() if password is None else BestAvailableEncryption(password)
        return self.key.private_bytes(Encoding.PEM, PrivateFormat.PKCS8, lock).decode()


def _rsa_key(bits: int) -> rsa.RSAPrivateKey:
    """Make an RSA key."""
    return rsa.generate_private_key(65537, bits)


def issue(
    name: str,
    issuer: Issued | None = None,
    host: str | None = None,
    rsa_bits: int | None = None,
) -> Issued:
    """Make an invented certificate, self-signed without an issuer. With a host, of a server."""
    curve = ec.SECP256R1()
    key = ec.generate_private_key(curve) if rsa_bits is None else _rsa_key(rsa_bits)
    subject = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, name)])
    now = datetime.now(UTC)
    builder = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(subject if issuer is None else issuer.certificate.subject)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - timedelta(days=1))
        .not_valid_after(now + timedelta(days=1))
        .add_extension(
            x509.BasicConstraints(ca=name.endswith("CA"), path_length=None),
            critical=True,
        )
    )
    if host is not None:
        names = x509.SubjectAlternativeName([x509.IPAddress(ipaddress.ip_address(host))])
        builder = builder.add_extension(names, critical=False)
    return Issued(builder.sign(key if issuer is None else issuer.key, SHA256()), key)


ROOT: Final = issue("Invented Company Root CA")
MIDDLE: Final = issue("Invented Company CA", ROOT)
COMPANY: Final = issue("EMPRESA INVENTADA:12ABC34501DE35", MIDDLE)
STRANGER: Final = issue("OUTRA EMPRESA INVENTADA", MIDDLE)
SERVER_ROOT: Final = issue("Invented Server CA")
WEAK: Final = issue("EMPRESA FRACA INVENTADA", MIDDLE, rsa_bits=1024)
"""Its key is too small on purpose: the TLS must refuse it."""


def damaged(old: str, new: str, start: int = 0) -> str:
    """Return the certificate of the company with these bytes of its DER, in hex, changed."""
    der = COMPANY.certificate.public_bytes(Encoding.DER)
    at = der.index(bytes.fromhex(old), start)
    changed = der[:at] + bytes.fromhex(new) + der[at + len(old) // 2 :]
    return ssl.DER_cert_to_PEM_cert(changed)


def _key_with(old: str, new: str) -> str:
    """Return the key of the company with these bytes of its DER, in hex, changed."""
    der = COMPANY.key.private_bytes(Encoding.DER, PrivateFormat.PKCS8, NoEncryption()).hex()
    assert old in der
    changed = base64.encodebytes(bytes.fromhex(der.replace(old, new, 1))).decode()
    return f"-----BEGIN PRIVATE KEY-----\n{changed}-----END PRIVATE KEY-----\n"


def _damaged_key() -> str:
    """Return the key of the company with the last bit of its private value changed."""
    value = cast("ec.EllipticCurvePrivateKey", COMPANY.key).private_numbers().private_value
    return _key_with(f"0420{value:064x}", f"0420{value ^ 1:064x}")


PEMS: Final[dict[str, str]] = CASES["pemTexts"] | {
    "root": ROOT.pem,
    "middle": MIDDLE.pem,
    "company": COMPANY.pem,
    "serverRoot": SERVER_ROOT.pem,
    "brokenMiddle": re.sub(r"\n.{20}", "\nAAAA", MIDDLE.pem, count=1),
    "damaged": damaged("30", "31", 4),
    "badVersion": damaged("a003020102", "a003020109"),
    "damagedKey": _damaged_key(),
    "badCurveKey": _key_with("2a8648ce3d030107", "2a8648ce3d030109"),
    "weak": WEAK.pem,
    "weakKey": WEAK.key_pem(),
    "companyKey": COMPANY.key_pem(),
    "strangerKey": STRANGER.key_pem(),
    "companyKeyEncrypted": COMPANY.key_pem(b"invented"),
    "rsaKey": rsa.generate_private_key(65537, 2048)
    .private_bytes(Encoding.PEM, PrivateFormat.PKCS8, NoEncryption())
    .decode(),
}
KEY_LINES: Final = [pem.split("\n")[1] for name, pem in PEMS.items() if "Key" in name]
HIDDEN: Final[list[str]] = [
    *CASES["secrets"],
    *(PEMS[name].split("\n")[1] for name in ("companyKey", "strangerKey", "company")),
]


def _filled(fields: Json) -> Json:
    """Return the fields in the names of Python, with each PEM in the place of its names."""
    return {
        re.sub("[A-Z]", lambda found: f"_{found[0].lower()}", name): (
            "".join(PEMS[each] for each in cast("Json", value)["pem"])
            if isinstance(value, dict)
            else value
        )
        for name, value in fields.items()
    }


def request_of(fn: str, change: Json | None = None) -> ReceivedInvoiceRequest:
    """Return the good request of a function, with a change."""
    base = CASES["base"]
    fields = {**base["request"], **base[fn], **(change or {})}
    return cast("ReceivedInvoiceRequest", FUNCTIONS[fn][1](**_filled(fields)))


def call(case: Json, base_url: str | None, options: Json | None = None) -> object:
    """Call the function of a case. With a base URL, against the fake server there."""
    fn, change = case["fn"], case.get("request", {})
    given: Json = {} if base_url is None else {"baseUrl": base_url, **CASES["base"]["options"]}
    request = None if change is None else request_of(fn, change)
    return FUNCTIONS[fn][0](
        request,
        **_filled({**given, **case.get("options", {})}),
        **options or {},
    )


def text_of(recipe: Json) -> str:
    """Return the text of a reply or a document."""
    text = CASES["texts"].get(recipe["text"], recipe["text"])
    for old, new in recipe.get("replace", []):
        assert old in text
        text = text.replace(old, new, 1)
    if "fill" in recipe:
        mark, by, times = recipe["fill"]
        text = text.replace(mark, by * times, 1)
    return text + " " * (recipe.get("padTo", 0) - len(text.encode()))


def _zipped(document: Json) -> str:
    """Return the docZip of a document."""
    given = {"NSU": document.get("nsu", "000000000000007")}
    given["schema"] = document.get("schema", "x_v1.01.xsd")
    names = "".join(f' {name}="{value}"' for name, value in given.items() if value is not None)
    content = document.get("content")
    if content is None:
        content = base64.b64encode(gzip.compress(text_of(document).encode())).decode()
    return f"<docZip{names}>{content}</docZip>"


def reply_of(recipe: Json) -> Answer:
    """Return the reply of the fake server."""
    documents = "".join(map(_zipped, recipe.get("documents", [])))
    body = text_of(recipe).replace("{documents}", documents)
    return Answer(recipe.get("status", 200), body, recipe.get("headers", {}))


def returns_of(expected: object, recipe: Json) -> object:
    """Return what a call must give, with the text of each document in the place of `sent`."""

    def read(document: Json, index: int) -> Json:
        sent = document["xml"] == "sent"
        return document | {"xml": text_of(recipe["documents"][index])} if sent else document

    if not isinstance(expected, dict):
        return expected
    result = cast("Json", expected)
    if "documents" not in result:
        return read(result, 0)
    return result | {"documents": [read(each, i) for i, each in enumerate(result["documents"])]}


def _spec_names(value: object) -> object:
    """Return a value with the field names of the rules."""
    if isinstance(value, dict):
        return {
            re.sub("_([a-z])", lambda found: found[1].upper(), name): _spec_names(each)
            for name, each in cast("Json", value).items()
        }
    if isinstance(value, tuple):
        return [_spec_names(each) for each in cast("tuple[object, ...]", value)]
    return value


def as_spec(result: object) -> object:
    """Return a result of the client as the cases write it."""
    return None if result is None else _spec_names(dataclasses.asdict(cast("Any", result)))


def refused(run: Callable[[], object], *, frames: bool = True) -> BrasilInterfaceApiError:
    """Return the error of a call, which has no cause and shows nothing secret (R10)."""
    error = failure(run)
    assert error.__cause__ is None
    assert error.__context__ is None
    shown = "".join(traceback.format_exception(error)) + repr(error) + repr(vars(error))
    assert [secret for secret in HIDDEN if secret in shown] == []
    # Tools that report errors print the values of each frame too.
    package = str(Path(_received_invoice_tls.__file__).parent)
    kept = [
        repr(value)
        for frame, _ in traceback.walk_tb(error.__traceback__)
        if frames and frame.f_code.co_filename.startswith(package)
        for name, value in frame.f_locals.items()
        if name != "server_ca_pem"  # only for a fake server
    ]
    assert [line for line in KEY_LINES if line in "".join(kept)] == []
    return error


def check_error(error: BrasilInterfaceApiError, expected: Json) -> None:
    """Compare an error with the one of a case. An error with no rule there may have any."""
    wanted: Json = {"retryAfter": None, "rule": error.rule, "says": (), "saysNot": (), **expected}
    assert [error.kind, error.rule, error.field] == [wanted[n] for n in ("kind", "rule", "field")]
    assert error.retry_after == wanted["retryAfter"]
    assert [text for text in wanted["says"] if text not in error.message] == []
    assert [text for text in wanted["saysNot"] if text in error.message] == []


@dataclasses.dataclass
class Seen:
    """One request the server saw, and the name in the certificate that came with it."""

    method: str
    path: str
    headers: dict[str, str]
    body: str
    client: str


class FakeServer(ThreadingHTTPServer):
    """HTTPS on 127.0.0.1 that takes only certificates of the invented company root."""

    def __init__(self, folder: Path, own: Issued) -> None:
        """Listen on a free port. The files are of invented certificates of this run."""
        super().__init__(("127.0.0.1", 0), _Handler)
        self.reply = reply_of({"text": "empty"})
        self.stream: Callable[[Callable[[bytes], object]], None] | None = None
        """Writes the whole reply itself, in the place of `reply`."""
        self.seen: list[Seen] = []
        (folder / "own.pem").write_text(own.pem + own.key_pem())
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(folder / "own.pem")
        context.load_verify_locations(cadata=ROOT.pem)
        context.verify_mode = ssl.CERT_REQUIRED
        self.tls = context
        # The handshake is in the thread of the connection, so a refused one does not stop others.
        self.socket = context.wrap_socket(
            self.socket,
            server_side=True,
            do_handshake_on_connect=False,
        )

    @property
    def base_url(self) -> str:
        """The address for the option `base_url`."""
        return f"https://127.0.0.1:{self.server_port}/"

    def handle_error(self, request: object, client_address: object) -> None:
        """Say nothing: many tests cut the connection."""


class _Handler(BaseHTTPRequestHandler):
    """Keeps the request and gives the reply."""

    def do_POST(self) -> None:
        """Answer one request."""
        server = cast("FakeServer", self.server)
        body = self.rfile.read(int(self.headers["content-length"])).decode()
        headers = {name.lower(): value for name, value in self.headers.items()}
        connection = cast("ssl.SSLSocket", self.connection)
        if server.tls.post_handshake_auth:
            self._ask_late(connection)
        peer = cast("Json", connection.getpeercert())
        name = dict(pair for each in peer["subject"] for pair in each)["commonName"]
        server.seen.append(Seen(self.command, self.path, headers, body, name))
        if server.stream is not None:
            server.stream(self.wfile.write)
            return
        payload = server.reply.body
        payload = payload if isinstance(payload, bytes) else payload.encode()
        self.send_response(server.reply.status)
        for header, value in ({"content-length": str(len(payload))} | server.reply.headers).items():
            self.send_header(header, value)
        self.end_headers()
        self.wfile.write(payload)

    def _ask_late(self, connection: ssl.SSLSocket) -> None:
        """Ask for the certificate now. It comes with the next read, after the next write."""
        connection.verify_client_post_handshake()
        self.send_response_only(100)
        self.end_headers()
        connection.settimeout(0.05)
        for _ in range(100):
            with contextlib.suppress(TimeoutError):
                connection.recv(1)
            if connection.getpeercert():
                break
        connection.settimeout(None)
