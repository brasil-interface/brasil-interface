# Copyright 2023-2026 Pietro Bondioli
"""The gov.br ID token and its keys: every check of govbr.R6 refuses."""

import hashlib
import hmac
import json
import time
from collections.abc import Callable
from typing import Final

import pytest
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
from jwt.algorithms import RSAAlgorithm

from brasil_interface_apis import govbr
from brasil_interface_apis.http import Reply
from tests.govbr_support import (
    ID_CLAIM,
    KEY,
    OTHER,
    WEAK_ISSUER,
    WEAK_JWK,
    WEAK_PAYLOAD,
    WEAK_SIGNATURE,
    Fake,
    b64,
    jwk_of,
    part,
    refused,
    signed,
)
from tests.support import Answer


@pytest.mark.parametrize(
    "change",
    [
        pytest.param({"nonce": "nonce-2"}, id="wrong nonce"),
        pytest.param({"nonce": None}, id="no nonce"),
        pytest.param({"aud": "another"}, id="wrong audience"),
        pytest.param({"aud": ["another"]}, id="audience list without the client"),
        pytest.param({"aud": None}, id="no audience"),
        pytest.param({"azp": "another"}, id="wrong azp"),
        pytest.param({"iss": "https://evil.example/"}, id="wrong issuer"),
        pytest.param({"iss": None}, id="no issuer"),
        pytest.param({"exp": time.time() - 1}, id="expired"),
        pytest.param({"exp": None}, id="no exp"),
        pytest.param({"exp": "99999999999"}, id="exp as text"),
        pytest.param({"exp": float("inf")}, id="endless exp"),
        pytest.param({"nbf": time.time() + 600}, id="not valid yet"),
        pytest.param({"nbf": True}, id="nbf of another type"),
        pytest.param({"sub": None}, id="no sub"),
        pytest.param({"sub": " "}, id="blank sub"),
        pytest.param({"sub": 191}, id="sub as a number"),
    ],
)
def test_refuses_the_claims(fake: Fake, change: dict[str, object]) -> None:
    """Good signature, bad claims: upstream (govbr.R6)."""
    fake.serve(signed(fake.claims(**change)))
    assert refused(fake.exchange) == ["upstream", "govbr.R6", None]


def test_a_fraction_of_nbf_counts(fake: Fake, monkeypatch: pytest.MonkeyPatch) -> None:
    """PyJWT cuts the fraction of nbf, which would let a token in up to a second early."""
    now = int(time.time())
    fake.serve(signed(fake.claims(nbf=now + 0.9)))
    monkeypatch.setattr(govbr.time, "time", lambda: now + 0.5)
    assert refused(fake.exchange) == ["upstream", "govbr.R6", None]


def hs256(fake: Fake) -> str:
    """Return a token signed with HS256, with the public key as the secret."""
    pem = KEY.public_key().public_bytes(
        serialization.Encoding.PEM,
        serialization.PublicFormat.SubjectPublicKeyInfo,
    )
    text = f"{part({'alg': 'HS256', 'kid': 'rsa1'})}.{part(fake.claims())}"
    return f"{text}.{b64(hmac.digest(pem, text.encode(), 'sha256'))}"


def changed(fake: Fake) -> str:
    """Return a token whose claims changed after the signature."""
    head, _, signature = signed(fake.claims()).split(".")
    return f"{head}.{part(fake.claims(sub='00000000272'))}.{signature}"


TOKENS: Final[list[tuple[str, Callable[[Fake], str]]]] = [
    ("issuer without its slash", lambda f: signed(f.claims(iss=f.issuer[:-1]))),
    ("alg none", lambda f: f"{part({'alg': 'none', 'kid': 'rsa1'})}.{part(f.claims())}."),
    ("HS256 with the public key as the secret", hs256),
    ("RS512", lambda f: signed(f.claims(), {"alg": "RS512"})),
    ("alg in lower case", lambda f: signed(f.claims(), {"alg": "rs256"})),
    ("unknown kid", lambda f: signed(f.claims(), {"kid": "rsa2"})),
    ("null kid", lambda f: signed(f.claims(), {"kid": None})),
    ("kid as a number", lambda f: signed(f.claims(), {"kid": 1})),
    ("unknown crit", lambda f: signed(f.claims(), {"crit": ["x"], "x": 1})),
    ("another key", lambda f: signed(f.claims(), key=OTHER)),
    (
        "a key inside the token",
        lambda f: signed(
            f.claims(),
            {"jwk": jwk_of(OTHER), "jku": f"{f.issuer}evil", "x5u": f"{f.issuer}evil"},
            OTHER,
        ),
    ),
    ("changed claims", changed),
    ("claims that are a list", lambda _: signed([ID_CLAIM])),
    ("not a token", lambda _: "x"),
]


@pytest.mark.parametrize("token", [pytest.param(make, id=name) for name, make in TOKENS])
def test_refuses_the_token(fake: Fake, token: Callable[[Fake], str]) -> None:
    """A token that breaks one check is upstream, and only the two addresses are asked (R6)."""
    fake.serve(token(fake))
    assert refused(fake.exchange) == ["upstream", "govbr.R6", None]
    assert [request[0] for request in fake.requests] == ["POST /token", "GET /jwk"]


def test_refuses_a_token_that_is_not_text(fake: Fake) -> None:
    """Half a surrogate pair makes the whole reply unreadable (DEC-801), so no key is asked."""
    fake.serve("\ud800")
    assert refused(fake.exchange) == ["upstream", "govbr.R5", None]
    assert [request[0] for request in fake.requests] == ["POST /token"]


def test_refuses_a_token_without_kid_even_with_one_key_without_kid(fake: Fake) -> None:
    """The token must name its key (govbr.R6)."""
    text = f"{part({'alg': 'RS256'})}.{part(fake.claims())}"
    signature = KEY.sign(text.encode(), padding.PKCS1v15(), hashes.SHA256())
    fake.serve(f"{text}.{b64(signature)}")
    nameless = jwk_of(KEY)
    del nameless["kid"]
    for key in (jwk_of(KEY), nameless):
        fake.serve_keys(key)
        assert refused(fake.exchange) == ["upstream", "govbr.R6", None]


@pytest.mark.parametrize(
    "keys",
    [
        pytest.param([jwk_of(KEY, use="enc")], id="a key for encryption"),
        pytest.param([jwk_of(KEY, alg="RS512")], id="a key for RS512"),
        pytest.param([jwk_of(KEY, kty="oct", k="AAAA")], id="a shared key"),
        pytest.param([jwk_of(KEY, n=1)], id="a modulus as a number"),
        pytest.param([{**RSAAlgorithm.to_jwk(KEY, as_dict=True), "kid": "rsa1"}], id="private"),
        pytest.param([jwk_of(KEY), jwk_of(OTHER)], id="two keys of one name"),
        pytest.param(["rsa1"], id="a key that is text"),
        pytest.param([], id="no key"),
    ],
)
def test_refuses_the_keys(fake: Fake, keys: list[object]) -> None:
    """No single good public key of that name: upstream (govbr.R6)."""
    fake.serve_keys(*keys)
    assert refused(fake.exchange) == ["upstream", "govbr.R6", None]


def test_skips_a_key_of_the_same_name_for_another_algorithm(fake: Fake) -> None:
    """Only an RS256 key counts as the key of that name (govbr.R6)."""
    fake.serve_keys(jwk_of(OTHER, alg="RS512"), jwk_of(KEY))
    fake.exchange()


def test_refuses_a_key_of_2047_bits(fake: Fake, monkeypatch: pytest.MonkeyPatch) -> None:
    """The RSA key has at least 2048 bits (govbr.R6). The rest of the token is good."""
    header = b64(b'{"alg":"RS256","kid":"rsa1"}')
    token = f"{header}.{b64(WEAK_PAYLOAD.encode())}.{WEAK_SIGNATURE}"
    replies = {"/token": {"id_token": token}, "/jwk": {"keys": [WEAK_JWK]}}

    def ask(_client: object, path: str, *_form: object, **_limit: object) -> Reply:
        return Reply(200, json.dumps(replies[path]))

    monkeypatch.setattr("brasil_interface_apis.govbr.send_secret", ask)
    assert refused(lambda: fake.exchange({"issuer": WEAK_ISSUER})) == ["upstream", "govbr.R6", None]


def test_refuses_a_key_with_the_exponent_1(fake: Fake) -> None:
    """With the exponent 1, the padded hash is its own signature (govbr.R6)."""
    text = signed(fake.claims()).rpartition(".")[0]
    prefix = bytes.fromhex("003031300d060960864801650304020105000420")
    padded = b"\0\x01" + b"\xff" * 202 + prefix + hashlib.sha256(text.encode()).digest()
    fake.serve(f"{text}.{b64(padded)}")
    fake.serve_keys(jwk_of(KEY, e="AQ"))
    assert refused(fake.exchange) == ["upstream", "govbr.R6", None]


def test_refuses_a_key_list_of_the_wrong_shape(fake: Fake) -> None:
    """A reply with no list of keys: upstream (govbr.R6)."""
    for body in ("{}", '{"keys":null}'):
        fake.jwk = Answer(body=body)
        assert refused(fake.exchange) == ["upstream", "govbr.R6", None]
