from __future__ import annotations

import datetime
import json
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


def _make_test_pfx(
    key_size: int = 2048,
    password: str = "test-only-pass",
    others: list[x509.Certificate] | None = None,
) -> tuple[bytes, bytes]:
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
        others,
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


@pytest.mark.parametrize(
    ("name", "accepted"), [("crl_full_urls", True), ("crl_relative_name", False)]
)
def test_refuses_a_file_with_a_relative_crl_name(name: str, accepted: bool) -> None:
    """Put a certificate next to the signer's. The key is made here, so that none is saved."""
    path = Path(__file__).parents[4] / "spec/cases/icpCertificate.json"
    cases = {c["id"]: c for c in json.loads(path.read_text(encoding="utf-8"))["cases"]}
    pem = cases[f"icpCertificate.inspect.{name}"]["args"][0]
    pfx, _ = _make_test_pfx(others=[x509.load_pem_x509_certificate(pem.encode())])
    data = CmsSignInput(content=b"abc", pfx=pfx, password="test-only-pass")
    if accepted:
        assert sign_cms(data).signature
        return
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        sign_cms(data)
    assert exc.value.kind == CryptoErrorKind.INVALID_INPUT
    assert exc.value.rule == "cmsSign.R2"


@pytest.mark.parametrize(
    ("field", "value", "kind"),
    [
        ("content", "a text", "invalid_input"),
        ("pfx", "a text", "invalid_input"),
        ("password", None, "invalid_argument"),
        ("password", b"bytes", "invalid_argument"),
        ("hash_algorithm", 256, "invalid_argument"),
    ],
)
def test_refuses_a_value_of_the_wrong_type(field: str, value: object, kind: str) -> None:
    given = {"content": b"abc", "pfx": b"abc", "password": "test-only-pass", field: value}
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        sign_cms(CmsSignInput(**given))
    want = "hashAlgorithm" if field == "hash_algorithm" else field
    assert (exc.value.kind, exc.value.field) == (kind, want)


@pytest.mark.parametrize("given", [None, 5, {"content": b"abc"}])
def test_refuses_what_is_not_an_input(given: object) -> None:
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        sign_cms(given)  # type: ignore[arg-type]
    assert (exc.value.kind, exc.value.field, exc.value.rule) == (
        "invalid_argument",
        "data",
        "C-OPT-2",
    )


def test_an_empty_hash_is_not_the_default() -> None:
    pfx, _ = _make_test_pfx()
    given = CmsSignInput(b"abc", pfx, "test-only-pass", "")  # type: ignore[arg-type]
    with pytest.raises(BrasilInterfaceCryptoError) as exc:
        sign_cms(given)
    assert exc.value.rule == "cmsSign.R4"


def test_a_hash_that_is_none_is_the_default() -> None:
    pfx, _ = _make_test_pfx()
    given = CmsSignInput(content=b"abc", pfx=pfx, password="test-only-pass", hash_algorithm=None)
    assert sign_cms(given).hash_algorithm == "SHA-256"
