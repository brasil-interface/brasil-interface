from __future__ import annotations

import datetime
import subprocess
import tempfile
from pathlib import Path

import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

from brasil_interface_crypto import (
    BrasilInterfaceCryptoError,
    CmsSignInput,
    CryptoErrorKind,
    sign_cms,
)


def _make_test_pfx(key_size: int = 2048, password: str = "test-only-pass") -> tuple[bytes, bytes]:
    key = rsa.generate_private_key(public_exponent=65537, key_size=key_size)
    subject = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "TEST-ONLY A1 Signer")])
    now = datetime.datetime(2026, 1, 1, tzinfo=datetime.UTC)
    cert = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(subject)
        .public_key(key.public_key())
        .serial_number(0x1234)
        .not_valid_before(now)
        .not_valid_after(now + datetime.timedelta(days=365))
        .add_extension(
            x509.KeyUsage(
                digital_signature=True,
                content_commitment=True,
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
        .sign(key, hashes.SHA256())
    )
    pfx = pkcs12.serialize_key_and_certificates(
        b"test-a1",
        key,
        cert,
        None,
        serialization.BestAvailableEncryption(password.encode("utf-8")),
    )
    cert_pem = cert.public_bytes(serialization.Encoding.PEM)
    return pfx, cert_pem


def test_sign_cms_and_verify_with_openssl() -> None:
    pfx, cert_pem = _make_test_pfx()
    content = b"TEST-ONLY document payload for detached CMS signing"
    res = sign_cms(CmsSignInput(content=content, pfx=pfx, password="test-only-pass"))
    assert res.format == "cms_detached_der"
    assert res.hash_algorithm == "SHA-256"
    assert res.signer_subject == "CN=TEST-ONLY A1 Signer"
    assert res.signer_serial_number == "1234"
    assert len(res.signature) > 100

    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp)
        (p / "doc.bin").write_bytes(content)
        (p / "sig.p7s").write_bytes(res.signature)
        (p / "ca.pem").write_bytes(cert_pem)
        proc = subprocess.run(
            [
                "openssl",
                "cms",
                "-verify",
                "-binary",
                "-inform",
                "DER",
                "-in",
                str(p / "sig.p7s"),
                "-content",
                str(p / "doc.bin"),
                "-CAfile",
                str(p / "ca.pem"),
                "-no_check_time",
                "-out",
                str(p / "out.bin"),
            ],
            capture_output=True,
            text=True,
        )
        assert proc.returncode == 0, proc.stderr

        # Tampered content must fail verification
        (p / "doc.bin").write_bytes(content + b"X")
        bad = subprocess.run(
            [
                "openssl",
                "cms",
                "-verify",
                "-binary",
                "-inform",
                "DER",
                "-in",
                str(p / "sig.p7s"),
                "-content",
                str(p / "doc.bin"),
                "-CAfile",
                str(p / "ca.pem"),
                "-no_check_time",
                "-out",
                str(p / "out2.bin"),
            ],
            capture_output=True,
            text=True,
        )
        assert bad.returncode != 0


def test_sign_cms_rejects_bad_inputs_without_leaking_password() -> None:
    pfx, _ = _make_test_pfx()
    secret_pw = "super-secret-wrong-pass-999"
    with pytest.raises(BrasilInterfaceCryptoError) as exc_info:
        sign_cms(CmsSignInput(content=b"abc", pfx=pfx, password=secret_pw))
    assert exc_info.value.kind == CryptoErrorKind.INVALID_INPUT
    assert exc_info.value.rule == "cmsSign.R2"
    assert secret_pw not in str(exc_info.value)

    with pytest.raises(BrasilInterfaceCryptoError) as exc_hash:
        sign_cms(
            CmsSignInput(
                content=b"abc",
                pfx=pfx,
                password="test-only-pass",
                hash_algorithm="SHA-1",  # type: ignore[arg-type]
            )
        )
    assert exc_hash.value.kind == CryptoErrorKind.INVALID_ARGUMENT
    assert exc_hash.value.rule == "cmsSign.R4"

    with pytest.raises(BrasilInterfaceCryptoError) as exc_size:
        sign_cms(CmsSignInput(content=b"abc", pfx=b"x" * (262_144 + 1), password="pw"))
    assert exc_size.value.kind == CryptoErrorKind.INVALID_INPUT
    assert exc_size.value.rule == "cmsSign.R1"

    weak_pfx, _ = _make_test_pfx(key_size=1024)
    with pytest.raises(BrasilInterfaceCryptoError) as exc_weak:
        sign_cms(CmsSignInput(content=b"abc", pfx=weak_pfx, password="test-only-pass"))
    assert exc_weak.value.kind == CryptoErrorKind.INVALID_INPUT
    assert exc_weak.value.rule == "cmsSign.R3"


def test_sign_cms_rfc4514_multi_rdn_and_legacy_pfx() -> None:
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    subject = x509.Name(
        [
            x509.NameAttribute(NameOID.COUNTRY_NAME, "BR"),
            x509.NameAttribute(NameOID.ORGANIZATION_NAME, "TEST-ONLY Org"),
            x509.NameAttribute(NameOID.ORGANIZATIONAL_UNIT_NAME, "Unit A"),
            x509.NameAttribute(NameOID.ORGANIZATIONAL_UNIT_NAME, "Unit B"),
            x509.NameAttribute(NameOID.COMMON_NAME, "José, Silva + Co:12345678909"),
        ]
    )
    now = datetime.datetime(2026, 1, 1, tzinfo=datetime.UTC)
    cert = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(subject)
        .public_key(key.public_key())
        .serial_number(0x5678)
        .not_valid_before(now)
        .not_valid_after(now + datetime.timedelta(days=365))
        .sign(key, hashes.SHA256())
    )
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp)
        (p / "k.pem").write_bytes(
            key.private_bytes(
                serialization.Encoding.PEM,
                serialization.PrivateFormat.PKCS8,
                serialization.NoEncryption(),
            )
        )
        (p / "c.pem").write_bytes(cert.public_bytes(serialization.Encoding.PEM))
        proc = subprocess.run(
            [
                "openssl",
                "pkcs12",
                "-export",
                "-legacy",
                "-certpbe",
                "PBE-SHA1-RC2-40",
                "-keypbe",
                "PBE-SHA1-3DES",
                "-inkey",
                str(p / "k.pem"),
                "-in",
                str(p / "c.pem"),
                "-out",
                str(p / "legacy.p12"),
                "-passout",
                "pass:test-legacy",
            ],
            capture_output=True,
            text=True,
        )
        if proc.returncode == 0:
            res = sign_cms(
                CmsSignInput(
                    content=b"legacy-payload",
                    pfx=(p / "legacy.p12").read_bytes(),
                    password="test-legacy",
                )
            )
            assert (
                res.signer_subject
                == r"CN=José\, Silva \+ Co:12345678909,OU=Unit B,OU=Unit A,O=TEST-ONLY Org,C=BR"
            )
