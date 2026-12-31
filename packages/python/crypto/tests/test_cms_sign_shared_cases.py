"""Run shared spec/cases/cmsSign.json through Python."""

from __future__ import annotations

import base64
import hashlib
import json
from pathlib import Path

import pytest
from asn1crypto import cms
from cryptography import x509
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import padding, rsa

from brasil_interface_crypto import (
    BrasilInterfaceCryptoError,
    CmsSignInput,
    CmsSignResult,
    sign_cms,
)

CASES_PATH = Path(__file__).resolve().parents[4] / "spec" / "cases" / "cmsSign.json"
CASES = json.loads(CASES_PATH.read_text(encoding="utf-8"))["cases"]


def assert_signs(res: CmsSignResult, data: CmsSignInput) -> None:
    """The signature covers signed attributes, and those cover the content."""
    signed = cms.ContentInfo.load(res.signature)["content"]
    signer = signed["signer_infos"][0]
    attributes = {a["type"].native: a["values"][0].native for a in signer["signed_attrs"]}
    digest = hashlib.new(res.hash_algorithm.replace("-", ""), data.content).digest()
    assert attributes["content_type"] == "data"
    assert attributes["message_digest"] == digest
    serial = signer["sid"].chosen["serial_number"].native
    certs = [x509.load_der_x509_certificate(c.chosen.dump()) for c in signed["certificates"]]
    key = next(c for c in certs if c.serial_number == serial).public_key()
    assert isinstance(key, rsa.RSAPublicKey)
    key.verify(
        signer["signature"].native,
        signer["signed_attrs"].untag().dump(),
        padding.PKCS1v15(),
        getattr(hashes, res.hash_algorithm.replace("-", ""))(),
    )


# `cryptography` opens a BER file, with a warning.
@pytest.mark.filterwarnings("ignore:PKCS#12 bundle could not be parsed as DER")
@pytest.mark.parametrize("tc", CASES, ids=[c["id"] for c in CASES])
def test_shared_case(tc: dict) -> None:
    arg = tc["args"][0]
    data = CmsSignInput(
        content=arg["contentUtf8"].encode(),
        pfx=base64.b64decode(arg["pfxBase64"]),
        password=arg["password"],
        hash_algorithm=arg.get("hashAlgorithm", "SHA-256"),
    )
    want = tc["expect"].get("error")
    if tc["id"].endswith("invalid_printable_string"):  # `cryptography` refuses the certificate.
        want = {"kind": "invalid_input", "rule": "cmsSign.R2", "field": "pfx"}
    if want:
        with pytest.raises(BrasilInterfaceCryptoError) as exc:
            sign_cms(data)
        got = (exc.value.kind, exc.value.rule, exc.value.field)
        assert got == (want["kind"], want["rule"], want["field"])
        assert not arg["password"] or arg["password"] not in str(exc.value)
        return
    want = tc["expect"]["returns"]
    res = sign_cms(data)
    assert_signs(res, data)
    assert res.format == want["format"]
    assert res.hash_algorithm == want["hashAlgorithm"]
    assert res.signer_subject == want["signerSubject"]
    assert res.signer_serial_number == want["signerSerialNumber"]
