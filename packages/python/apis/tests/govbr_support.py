# Copyright 2023-2026 Pietro Bondioli
"""An invented gov.br: keys, tokens and server replies. Every person, client and code is too."""

import base64
import dataclasses
import json
import time
import traceback
from collections.abc import Callable
from typing import Any, Final

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import padding, rsa
from jwt.algorithms import RSAAlgorithm

from brasil_interface_apis import govbr
from brasil_interface_apis.govbr import ExchangeRequest, GovbrSession
from tests.support import Answer, failure

VERIFIER: Final = "invented-verifier-0123456789-0123456789-abcdef"
CLIENT: Final = "test-client.example"
ID_CLAIM: Final = "00000000191"
CREDENTIAL: Final = "invented-secret"
HIDDEN: Final = (CREDENTIAL, "invented-code", VERIFIER, "state-1", "nonce-1", ID_CLAIM, "eyJ")
MIB: Final = 1024 * 1024

# New keys in each run.
KEY: Final = rsa.generate_private_key(65537, 2048)
OTHER: Final = rsa.generate_private_key(65537, 2048)

WEAK_N: Final = (
    "W4lr1GTCRD6_HhIH57neSHq3yKhsN_ZeVQHjBQh6i-"
    "iE4CsUU9710dhdY1Bw4RdH_UA7NCohxstqvPukUiHJDjo6nAvOJfU6OoWh2_B2FttddBXp7ImiGxd0mszcFrmX-"
    "yOj31EvAjzLkKlxzXvohzywsrN8seu_HtCrWjw3AQWPZcZ_XZS-"
    "doNyakVATAnQZgGkzSB7gclSCS0lfR4mRExX9i-BX9nqHJG3zcJdCo-7KDSEZQKdm_tJVov5EEybRhW2YCmOZ-"
    "PbeKqOfTiY6OhNPMIFV3ISG44XyVRKwVOThvxglMyP3wl67NXoqaLoUDkfXapZ1-AkILLOFTmOIQ"
)
WEAK_SIGNATURE: Final = (
    "SUSQ03FcZWA8PmfFJPfVdM_DZ4v4hRzMXypjs1BInTsn8RWRu0b9OEWBfTrpL0v4zSjizWgxe2IBRefkIjC3RnYG"
    "-hGSYjBkAwGOY5dhMjYEoYfoxMl9qdOSKegHIIxqrHACDNMGLwd43gkkuDw34qd5k7dKSX6NnbwowuqUVZ3P2XEt"
    "0IeHK07ULxt9LSf-EOF9GdEcLsRVzo2Ma-foOeCIxC3Cm5R7OseHxYuXuzpCGcNOmo51yLfl6pgTHfACkadiTz--"
    "IYzyauZ1Yov9J3D2RllyYF59obWYdaxOGSr8ARzpfYHAip82oEsw-lX-_0mIwcRRUUG0zPsDXmJZJQ"
)
WEAK_ISSUER: Final = "http://127.0.0.1:9/"
WEAK_PAYLOAD: Final = (
    '{"iss":"http://127.0.0.1:9/","aud":"test-client.example","sub":"00000000191",'
    '"nonce":"nonce-1","exp":4102444800}'
)
# An invented RSA key of 2047 bits, public part only. It made WEAK_SIGNATURE of WEAK_PAYLOAD.
WEAK_JWK: Final[dict[str, object]] = {
    "kid": "rsa1",
    "kty": "RSA",
    "e": "AQAB",
    "n": WEAK_N,
}


def jwk_of(key: rsa.RSAPrivateKey, **change: object) -> dict[str, object]:
    """Return the public JWK of a key, named rsa1."""
    return {**RSAAlgorithm.to_jwk(key.public_key(), as_dict=True), "kid": "rsa1", **change}


def b64(value: bytes) -> str:
    """Return base64url without padding."""
    return base64.urlsafe_b64encode(value).decode().rstrip("=")


def part(value: object) -> str:
    """Return one JSON part of a token."""
    return b64(json.dumps(value).encode())


def signed(
    payload: object,
    header: dict[str, object] | None = None,
    key: rsa.RSAPrivateKey = KEY,
) -> str:
    """Return a token signed with RS256, whatever its header says."""
    text = f"{part({'alg': 'RS256', 'kid': 'rsa1', **(header or {})})}.{part(payload)}"
    return f"{text}.{b64(key.sign(text.encode(), padding.PKCS1v15(), hashes.SHA256()))}"


@dataclasses.dataclass
class Fake:
    """The local server: its replies, and the requests it saw."""

    issuer: str = ""
    token: Answer = dataclasses.field(default_factory=Answer)
    jwk: Answer = dataclasses.field(default_factory=Answer)
    requests: list[tuple[str, dict[str, str], str]] = dataclasses.field(
        default_factory=list[tuple[str, dict[str, str], str]],
    )

    def claims(self, **change: object) -> dict[str, object]:
        """Return good claims with a change. A change to None removes the claim."""
        good = {
            "iss": self.issuer,
            "aud": CLIENT,
            "sub": ID_CLAIM,
            "nonce": "nonce-1",
            "exp": int(time.time()) + 60,
            **change,
        }
        return {name: value for name, value in good.items() if value is not None}

    def serve(self, token: object) -> None:
        """Answer the code with this ID token."""
        self.token = Answer(body=json.dumps({"access_token": "invented", "id_token": token}))

    def serve_keys(self, *keys: object) -> None:
        """Answer the key address with these keys."""
        self.jwk = Answer(body=json.dumps({"keys": keys}))

    def exchange(self, change: dict[str, Any] | None = None, timeout: float = 5) -> GovbrSession:
        """Trade the code, with a change to the request."""
        request = ExchangeRequest(
            client_id=CLIENT,
            client_secret=CREDENTIAL,
            redirect_uri="https://app.example/back",
            code="invented-code",
            state="state-1",
            expected_state="state-1",
            expected_nonce="nonce-1",
            code_verifier=VERIFIER,
            issuer=self.issuer,
        )
        return govbr.exchange_code(dataclasses.replace(request, **(change or {})), timeout=timeout)


def refused(call: Callable[[], object]) -> list[str | None]:
    """Return kind, rule and field of the error, which holds nothing secret (govbr.R8)."""
    error = failure(call)
    assert error.__cause__ is None
    assert error.__context__ is None
    shown = "".join(traceback.format_exception(error)) + repr(error) + repr(vars(error))
    assert [secret for secret in HIDDEN if secret in shown] == []
    return [error.kind, error.rule, error.field]
