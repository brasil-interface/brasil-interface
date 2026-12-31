"""Tests for brasil_interface_crypto.icp_certificate."""

from __future__ import annotations

import json
import signal
from datetime import UTC, datetime
from pathlib import Path

import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID, ObjectIdentifier

from brasil_interface_crypto.icp_certificate import (
    BrasilInterfaceCryptoError,
    inspect_certificate,
)

HOSTILE = json.loads(
    (
        Path(__file__).resolve().parents[4] / "spec/domains/icpCertificate/hostile-chains.json"
    ).read_text(encoding="utf-8")
)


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


@pytest.mark.parametrize("hostile", HOSTILE["sets"], ids=[s["id"] for s in HOSTILE["sets"]])
@pytest.mark.parametrize("roots", [None, [HOSTILE["root"]]], ids=["default_roots", "own_root"])
def test_hostile_chains_end_fast(hostile: dict, roots: list[str] | None) -> None:
    def too_slow(*_: object) -> None:
        raise TimeoutError

    previous = signal.signal(signal.SIGALRM, too_slow)
    signal.alarm(2)
    try:
        info = inspect_certificate(
            hostile["leaf"],
            intermediates_pem=hostile["intermediates"],
            roots_pem=roots,
            now=HOSTILE["now"],
        )
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)
    assert info.chain_valid is False
    assert info.failure_reason == "unknown_root"
