"""Tests for brasil_interface_crypto.icp_certificate."""

from __future__ import annotations

import asyncio
import json
import signal
import threading
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime
from pathlib import Path

import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID, ObjectIdentifier

from brasil_interface_crypto.icp_certificate import (
    BrasilInterfaceCryptoError,
    IcpCertificateInfo,
    _string_value,
    inspect_certificate,
)
from brasil_interface_crypto.roots import DEFAULT_ROOTS_PEM

SPEC = Path(__file__).resolve().parents[4] / "spec/domains/icpCertificate"
HOSTILE = [
    {**hostile_set, "root": doc["root"], "now": doc["now"]}
    for file in ("hostile-chains.json", "hostile-chains-signed.json")
    for doc in [json.loads((SPEC / file).read_text(encoding="utf-8"))]
    for hostile_set in doc["sets"]
]


def _make_chain(
    not_before: datetime,
    not_after: datetime,
    *,
    digital_signature: bool = True,
    client_auth: bool = False,
    icp_oid: str | None = None,
    icp_val: str | None = None,
) -> tuple[str, str]:
    ca_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    ca_name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "TEST-ONLY ICP-Brasil Root")])
    ca_cert = (
        x509.CertificateBuilder()
        .subject_name(ca_name)
        .issuer_name(ca_name)
        .public_key(ca_key.public_key())
        .serial_number(1)
        .not_valid_before(datetime(2020, 1, 1, tzinfo=UTC))
        .not_valid_after(datetime(2035, 1, 1, tzinfo=UTC))
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .add_extension(
            x509.KeyUsage(
                digital_signature=False,
                content_commitment=False,
                key_encipherment=False,
                data_encipherment=False,
                key_agreement=False,
                key_cert_sign=True,
                crl_sign=True,
                encipher_only=False,
                decipher_only=False,
            ),
            critical=True,
        )
        .sign(ca_key, hashes.SHA256())
    )

    leaf_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    builder = (
        x509.CertificateBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "TEST-ONLY Holder")]))
        .issuer_name(ca_name)
        .public_key(leaf_key.public_key())
        .serial_number(2)
        .not_valid_before(not_before)
        .not_valid_after(not_after)
        .add_extension(
            x509.KeyUsage(
                digital_signature=digital_signature,
                content_commitment=False,
                key_encipherment=False,
                data_encipherment=False,
                key_agreement=False,
                key_cert_sign=False,
                crl_sign=False,
                encipher_only=False,
                decipher_only=False,
            ),
            critical=True,
        )
    )
    if client_auth:
        builder = builder.add_extension(
            x509.ExtendedKeyUsage([ExtendedKeyUsageOID.CLIENT_AUTH]), critical=False
        )
    if icp_oid and icp_val:
        raw = icp_val.encode("utf-8")
        encoded = bytes([0x0C, len(raw)]) + raw
        builder = builder.add_extension(
            x509.SubjectAlternativeName([x509.OtherName(ObjectIdentifier(icp_oid), encoded)]),
            critical=False,
        )
    leaf_cert = builder.sign(ca_key, hashes.SHA256())
    return (
        ca_cert.public_bytes(serialization.Encoding.PEM).decode("utf-8"),
        leaf_cert.public_bytes(serialization.Encoding.PEM).decode("utf-8"),
    )


def test_valid_ecpf() -> None:
    ca_pem, leaf_pem = _make_chain(
        datetime(2025, 1, 1, tzinfo=UTC),
        datetime(2028, 1, 1, tzinfo=UTC),
        client_auth=True,
        icp_oid="2.16.76.1.3.1",
        icp_val="010119901234567890900000000000",
    )
    info = inspect_certificate(leaf_pem, roots_pem=[ca_pem], now="2026-06-01", purpose="signing")
    assert info.kind == "eCPF"
    assert info.cpf == "12345678909"
    assert info.chain_valid is True
    assert info.status == "chain_ok_revocation_unchecked"
    assert info.revocation == "not_checked"


def test_bad_cases() -> None:
    ca_pem, leaf_pem = _make_chain(
        datetime(2025, 1, 1, tzinfo=UTC),
        datetime(2026, 1, 1, tzinfo=UTC),
        icp_oid="2.16.76.1.3.3",
        icp_val="12345678000195",
    )
    expired = inspect_certificate(leaf_pem, roots_pem=[ca_pem], now="2026-06-01")
    assert expired.chain_valid is False
    assert expired.status == "invalid"
    assert expired.failure_reason == "expired"

    unknown = inspect_certificate(leaf_pem, now="2025-06-01")
    assert unknown.chain_valid is False
    assert unknown.failure_reason == "unknown_root"

    wrong = inspect_certificate(
        leaf_pem, roots_pem=[ca_pem], now="2025-06-01", purpose="clientAuth"
    )
    assert wrong.chain_valid is False
    assert wrong.failure_reason == "wrong_purpose"

    with pytest.raises(BrasilInterfaceCryptoError):
        inspect_certificate("not-a-pem")
    with pytest.raises(BrasilInterfaceCryptoError):
        inspect_certificate(leaf_pem, purpose="bogus")


@pytest.mark.parametrize("hostile", HOSTILE, ids=[s["id"] for s in HOSTILE])
@pytest.mark.parametrize("own_root", [False, True], ids=["default_roots", "own_root"])
def test_hostile_chains_end_fast(hostile: dict, *, own_root: bool) -> None:
    def too_slow(*_: object) -> None:
        raise TimeoutError

    previous = signal.signal(signal.SIGALRM, too_slow)
    signal.alarm(2)
    try:
        info = inspect_certificate(
            hostile["leaf"],
            intermediates_pem=hostile["intermediates"],
            roots_pem=[hostile["root"]] if own_root else None,
            now=hostile["now"],
        )
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)
    assert info.chain_valid is False
    assert info.failure_reason == "unknown_root"


def test_works_inside_a_running_event_loop() -> None:
    ca_pem, leaf_pem = _make_chain(
        datetime(2025, 1, 1, tzinfo=UTC), datetime(2028, 1, 1, tzinfo=UTC)
    )

    async def inside() -> str | None:
        return inspect_certificate(leaf_pem, roots_pem=[ca_pem], now="2026-06-01").failure_reason

    assert asyncio.run(inside()) is None


def test_root_over_the_pem_limit_is_handled_as_a_malformed_one() -> None:
    ca_pem, leaf_pem = _make_chain(
        datetime(2025, 1, 1, tzinfo=UTC), datetime(2028, 1, 1, tzinfo=UTC)
    )
    for root in ("not-a-pem", ca_pem.ljust(65_537, "x")):
        info = inspect_certificate(leaf_pem, roots_pem=[ca_pem, root], now="2026-06-01")
        assert info.failure_reason == "invalid_chain"


def test_size_of_all_intermediates_is_limited_before_the_certificate_is_read() -> None:
    at_the_limit = ["x" * 65_536] * 8
    with pytest.raises(BrasilInterfaceCryptoError) as at_limit:
        inspect_certificate("not-a-pem", intermediates_pem=at_the_limit)
    assert at_limit.value.kind == "invalid_input"
    with pytest.raises(BrasilInterfaceCryptoError) as over:
        inspect_certificate("not-a-pem", intermediates_pem=[*at_the_limit, "x"])
    assert (over.value.kind, over.value.rule, over.value.field) == (
        "invalid_argument",
        "icpCertificate.R1",
        "intermediatesPem",
    )


def test_malformed_certificates_give_invalid_input_or_a_result() -> None:
    path = Path(__file__).resolve().parents[4] / "spec/domains/icpCertificate/malformed.json"
    doc = json.loads(path.read_text(encoding="utf-8"))

    def inspect(pem: str) -> IcpCertificateInfo | None:
        try:
            return inspect_certificate(
                pem, intermediates_pem=[doc["ca"]], roots_pem=[doc["root"]], now=doc["now"]
            )
        except BrasilInterfaceCryptoError as exc:
            assert exc.kind == "invalid_input"
            return None

    for pem in doc["malformed"].values():
        inspect(pem)
    for pem in doc["refused"].values():
        assert (info := inspect(pem)) is None or not info.chain_valid
    for pem in doc["noHolder"].values():
        assert (info := inspect(pem)) is None or info.cpf is None


def test_the_roots_of_the_package_pass() -> None:
    for root in DEFAULT_ROOTS_PEM:
        assert inspect_certificate(root, now="2026-06-01").chain_valid


def test_malformed_san_is_invalid_input() -> None:
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "TEST-ONLY Holder")])
    san = x509.UnrecognizedExtension(ObjectIdentifier("2.5.29.17"), b"\x30\x20\xa0")
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(3)
        .not_valid_before(datetime(2025, 1, 1, tzinfo=UTC))
        .not_valid_after(datetime(2028, 1, 1, tzinfo=UTC))
        .add_extension(san, critical=False)
        .sign(key, hashes.SHA256())
    )
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        inspect_certificate(cert.public_bytes(serialization.Encoding.PEM).decode("utf-8"))
    assert exc.value.kind == "invalid_input"


def test_constructed_value_is_skipped() -> None:
    digits = b"010119901234567890900000000000"
    assert _string_value(bytes([0x04, len(digits)]) + digits) == digits
    assert _string_value(bytes([0x24, len(digits)]) + digits) == b""


def test_deep_nesting_gives_invalid_input_or_a_result_on_a_small_stack() -> None:
    path = Path(__file__).resolve().parents[4] / "spec/domains/icpCertificate/nested.json"
    doc = json.loads(path.read_text(encoding="utf-8"))

    def check(leaf: str, cas: list[str]) -> None:
        try:
            inspect_certificate(
                leaf, intermediates_pem=cas, roots_pem=[doc["root"]], now=doc["now"]
            )
        except BrasilInterfaceCryptoError as exc:
            assert exc.kind == "invalid_input"

    def run() -> None:
        for pem in doc["certificates"].values():
            check(pem, [doc["ca"]])
        for pem in doc["intermediates"].values():
            check(doc["leaf"], [pem, doc["ca"]])

    before = threading.stack_size(512 * 1024)
    try:
        with ThreadPoolExecutor(max_workers=1) as pool:
            pool.submit(run).result()
    finally:
        threading.stack_size(before)


def test_an_extension_that_cannot_be_read_does_not_pass_signing() -> None:
    path = Path(__file__).resolve().parents[4] / "spec/domains/icpCertificate/signing.json"
    doc = json.loads(path.read_text(encoding="utf-8"))
    for name, pem in doc["refused"].items():
        try:
            info = inspect_certificate(
                pem,
                intermediates_pem=[doc["ca"]],
                roots_pem=[doc["root"]],
                now=doc["now"],
                purpose="signing",
            )
        except BrasilInterfaceCryptoError as exc:
            assert exc.kind == "invalid_input", name
        else:
            assert not info.chain_valid, name


@pytest.mark.parametrize("field", ["intermediates_pem", "roots_pem"])
@pytest.mark.parametrize("value", ["one text", [1]])
def test_refuses_an_option_that_is_not_a_list_of_texts(field: str, value: object) -> None:
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        inspect_certificate("not-a-pem", **{field: value})
    assert (exc.value.kind, exc.value.rule) == ("invalid_argument", "C-OPT-2")


@pytest.mark.parametrize("value", ["bogus", [], ["signing"], {}])
def test_refuses_a_purpose_that_is_not_one_of_the_names(value: object) -> None:
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        inspect_certificate("not-a-pem", purpose=value)
    assert (exc.value.kind, exc.value.rule) == ("invalid_argument", "icpCertificate.R5")


def test_an_option_that_is_none_is_absent() -> None:
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        inspect_certificate(
            "not-a-pem", intermediates_pem=None, roots_pem=None, now=None, purpose=None
        )
    assert exc.value.kind == "invalid_input"
