"""Run shared spec/cases/cmsSign.json through Python."""

from __future__ import annotations

import base64
import json
from pathlib import Path

import pytest

from brasil_interface_crypto import BrasilInterfaceCryptoError, CmsSignInput, sign_cms

CASES_PATH = Path(__file__).resolve().parents[4] / "spec" / "cases" / "cmsSign.json"
CASES = json.loads(CASES_PATH.read_text(encoding="utf-8"))["cases"]


@pytest.mark.parametrize("tc", CASES, ids=[c["id"] for c in CASES])
def test_shared_case(tc: dict) -> None:
    arg = tc["args"][0]
    data = CmsSignInput(
        content=arg["contentUtf8"].encode(),
        pfx=base64.b64decode(arg["pfxBase64"]),
        password=arg["password"],
    )
    if "error" in tc["expect"]:
        want = tc["expect"]["error"]
        with pytest.raises(BrasilInterfaceCryptoError) as exc:
            sign_cms(data)
        got = (exc.value.kind, exc.value.rule, exc.value.field)
        assert got == (want["kind"], want["rule"], want["field"])
        assert arg["password"] not in str(exc.value)
        return
    want = tc["expect"]["returns"]
    res = sign_cms(data)
    assert res.signature
    assert res.format == want["format"]
    assert res.hash_algorithm == want["hashAlgorithm"]
    assert res.signer_subject == want["signerSubject"]
    assert res.signer_serial_number == want["signerSerialNumber"]
