"""Run shared spec/cases/icpCertificate.json through Python."""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from brasil_interface_crypto.icp_certificate import BrasilInterfaceCryptoError, inspect_certificate

CASES_PATH = Path(__file__).resolve().parents[4] / "spec" / "cases" / "icpCertificate.json"
CASES = json.loads(CASES_PATH.read_text(encoding="utf-8"))["cases"]


@pytest.mark.parametrize("tc", CASES, ids=[c["id"] for c in CASES])
def test_shared_case(tc: dict) -> None:
    opts = tc.get("options") or {}
    exp = tc["expect"]
    if "error" in exp:
        with pytest.raises(BrasilInterfaceCryptoError) as exc:
            inspect_certificate(
                tc["args"][0],
                intermediates_pem=opts.get("intermediatesPem"),
                roots_pem=opts.get("rootsPem"),
                now=opts.get("now"),
                purpose=opts.get("purpose", "any"),
            )
        assert exc.value.kind == exp["error"]["kind"]
        return

    info = inspect_certificate(
        tc["args"][0],
        intermediates_pem=opts.get("intermediatesPem"),
        roots_pem=opts.get("rootsPem"),
        now=opts.get("now"),
        purpose=opts.get("purpose", "any"),
    )
    want = exp["returns"]
    assert info.kind == want["kind"]
    assert info.cpf == want["cpf"]
    assert info.cnpj == want["cnpj"]
    assert info.chain_valid is want["chainValid"]
    assert info.revocation == want["revocation"]
    assert info.status == want["status"]
    assert info.purposes == want.get("purposes", info.purposes)
    # A list holds the reasons the rule allows (icpCertificate.R3).
    reasons = want["failureReason"]
    assert info.failure_reason in (reasons if isinstance(reasons, list) else [reasons])
