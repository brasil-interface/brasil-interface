# Copyright 2023-2026 Pietro Bondioli
"""The gov.br login client against a local server: arguments, requests, replies and errors."""

import base64
import dataclasses
import hashlib
import time
import urllib.parse
from typing import Any, Final

import pytest

from brasil_interface_apis import govbr
from brasil_interface_apis.govbr import AuthorizationRequest, ExchangeRequest, GovbrSession
from tests.govbr_support import (
    CLIENT,
    CREDENTIAL,
    HIDDEN,
    ID_CLAIM,
    MIB,
    VERIFIER,
    Fake,
    b64,
    refused,
    signed,
)
from tests.support import Answer

BASE: Final = AuthorizationRequest(
    client_id=CLIENT,
    redirect_uri="https://app.example/back?a=1&b=2",
    state="state-1",
    nonce="nonce-1",
    code_verifier=VERIFIER,
)


def url_with(change: dict[str, Any]) -> str:
    """Return the login address, with a change to the request."""
    return govbr.authorization_url(dataclasses.replace(BASE, **change))


def test_builds_the_production_address_with_the_challenge_and_not_the_verifier() -> None:
    """Every parameter of govbr.R2 is there."""
    text = govbr.authorization_url(BASE)
    address, _, query = text.partition("?")
    assert address == "https://sso.acesso.gov.br/authorize"
    assert dict(urllib.parse.parse_qsl(query, strict_parsing=True)) == {
        "response_type": "code",
        "client_id": CLIENT,
        "scope": "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken",
        "redirect_uri": "https://app.example/back?a=1&b=2",
        "nonce": "nonce-1",
        "state": "state-1",
        "code_challenge": b64(hashlib.sha256(VERIFIER.encode()).digest()),
        "code_challenge_method": "S256",
    }
    assert VERIFIER not in text


def test_computes_the_challenge_of_rfc_7636_appendix_b() -> None:
    """The example of the RFC gives its challenge."""
    url = url_with({"code_verifier": "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"})
    assert "code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&" in url


@pytest.mark.parametrize(
    "issuer",
    [
        govbr.STAGING_ISSUER,
        govbr.STAGING_ISSUER[:-1],
        "http://127.0.0.1:8080",
        "http://127.0.0.1:65535/",
    ],
)
def test_takes_the_issuer(issuer: str) -> None:
    """The final slash is optional (govbr.R1)."""
    assert url_with({"issuer": issuer}).startswith(f"{issuer.removesuffix('/')}/authorize?")


@pytest.mark.parametrize(
    "issuer",
    [
        "",
        1,
        "http://sso.acesso.gov.br/",
        "https://sso.acesso.gov.br//",
        "https://sso.acesso.gov.br/\n",
        "https://sso.acesso.gov.br.evil.example/",
        "https://user@sso.acesso.gov.br/",
        "http://localhost:8080/",
        "http://127.0.0.1/",
        "http://127.0.0.1:0/",
        "http://127.0.0.1:65536/",
        "http://127.0.0.1:8080@evil.example/",
        "http://127.0.0.1:8080/x/",
        "https://127.0.0.1:8080/",
    ],
)
def test_refuses_the_issuer(issuer: object) -> None:
    """Any other issuer is invalid_argument, in both functions (govbr.R1)."""
    expected = ["invalid_argument", "govbr.R1", "issuer"]
    assert refused(lambda: url_with({"issuer": issuer})) == expected
    assert refused(lambda: Fake().exchange({"issuer": issuer})) == expected


@pytest.mark.parametrize(
    ("change", "rule", "field"),
    [
        ({"client_id": " "}, "govbr.R2", "clientId"),
        ({"redirect_uri": ""}, "govbr.R2", "redirectUri"),
        ({"state": ""}, "govbr.R2", "state"),
        ({"state": "\ud800"}, "govbr.R2", "state"),
        ({"nonce": None}, "govbr.R2", "nonce"),
        ({"scope": "email openid2"}, "govbr.R2", "scope"),
        ({"code_verifier": None}, "govbr.R3", "codeVerifier"),
        ({"code_verifier": "a" * 42}, "govbr.R3", "codeVerifier"),
        ({"code_verifier": "a" * 129}, "govbr.R3", "codeVerifier"),
        ({"code_verifier": "a" * 43 + "+"}, "govbr.R3", "codeVerifier"),
        ({"code_verifier": "a" * 43 + "\n"}, "govbr.R3", "codeVerifier"),
    ],
)
def test_refuses_the_argument(change: dict[str, Any], rule: str, field: str) -> None:
    """A bad value is invalid_argument and names its field (govbr.R2, govbr.R3)."""
    assert refused(lambda: url_with(change)) == ["invalid_argument", rule, field]


def test_none_is_the_default_of_an_optional_field() -> None:
    """None means that the option is absent (C-OPT-2)."""
    assert url_with({"scope": None, "issuer": None}) == govbr.authorization_url(BASE)


@pytest.mark.parametrize("request_", [None, {"state": "state-1"}, "x"])
def test_refuses_what_is_not_a_request(request_: Any) -> None:  # noqa: ANN401
    """No error of the language goes out (C-ERR-6)."""
    expected = ["invalid_argument", "C-OPT-2", "request"]
    assert refused(lambda: govbr.authorization_url(request_)) == expected
    assert refused(lambda: govbr.exchange_code(request_)) == expected


def test_the_requests_print_nothing_secret() -> None:
    """The repr hides the secret and the values of the session (govbr.R8)."""
    exchange = ExchangeRequest(
        client_id=CLIENT,
        client_secret=CREDENTIAL,
        redirect_uri="https://app.example/back",
        code="invented-code",
        state="state-1",
        expected_state="state-1",
        expected_nonce="nonce-1",
        code_verifier=VERIFIER,
    )
    shown = repr(BASE) + repr(exchange)
    assert CLIENT in shown
    assert [secret for secret in HIDDEN if secret in shown] == []


def test_sends_the_code_once_and_returns_who_logged_in(fake: Fake) -> None:
    """One POST with the code and the client, one GET for the keys (govbr.R5, govbr.R7)."""
    now = int(time.time())
    claims = fake.claims(
        exp=now + 60,
        nbf=now - 1,
        iat=now + 30,  # no rule reads iat: a clock a little behind must not refuse a login
        azp=CLIENT,
        aud=["another", CLIENT],
        name="Pessoa Inventada",
        email="pessoa@example.com",
        email_verified="true",
        amr=["passwd", "captcha"],
        reliability_info={"level": "gold"},
    )
    fake.serve(signed(claims))
    assert fake.exchange({"issuer": fake.issuer[:-1]}) == GovbrSession(
        sub=ID_CLAIM,
        issuer=fake.issuer,
        expires_at=now + 60,
        name="Pessoa Inventada",
        email="pessoa@example.com",
        email_verified=True,
        amr=("passwd", "captcha"),
        level="gold",
    )
    (token, sent, body), (keys, asked, _) = fake.requests
    assert (token, keys) == ("POST /token", "GET /jwk")
    basic = base64.b64encode(f"{CLIENT}:{CREDENTIAL}".encode()).decode()
    assert sent["authorization"] == f"Basic {basic}"
    assert sent["content-type"] == "application/x-www-form-urlencoded"
    assert "authorization" not in asked
    assert dict(urllib.parse.parse_qsl(body, strict_parsing=True)) == {
        "grant_type": "authorization_code",
        "code": "invented-code",
        "redirect_uri": "https://app.example/back",
        "code_verifier": VERIFIER,
    }


@pytest.mark.parametrize(
    ("change", "verified", "level"),
    [
        ({}, None, None),
        ({"email_verified": False}, False, None),
        ({"email_verified": "false"}, False, None),
        ({"email_verified": True}, True, None),
        ({"email_verified": 1, "name": 1, "amr": [1], "reliability_info": 1}, None, None),
        ({"amr": "passwd", "reliability_info": {"level": "silver"}}, None, "silver"),
    ],
)
def test_reads_the_optional_claims(
    fake: Fake,
    change: dict[str, object],
    verified: object,
    level: str | None,
) -> None:
    """A claim that is absent or of another type is None (govbr.R7)."""
    fake.serve(signed(fake.claims(**change)))
    got = fake.exchange()
    assert (got.email_verified, got.level, got.name, got.amr) == (verified, level, None, None)


def test_refuses_a_state_of_another_session_before_any_request(fake: Fake) -> None:
    """A state that differs is invalid_input (govbr.R4)."""
    got = refused(lambda: fake.exchange({"state": "state-2"}))
    assert got == ["invalid_input", "govbr.R4", "state"]
    assert fake.requests == []


@pytest.mark.parametrize(
    ("name", "field"),
    [
        ("client_id", "clientId"),
        ("client_secret", "clientSecret"),
        ("redirect_uri", "redirectUri"),
        ("code", "code"),
        ("state", "state"),
        ("expected_state", "expectedState"),
        ("expected_nonce", "expectedNonce"),
    ],
)
def test_needs_every_argument(fake: Fake, name: str, field: str) -> None:
    """A blank argument is invalid_argument, before any request (govbr.R4)."""
    assert refused(lambda: fake.exchange({name: ""})) == ["invalid_argument", "govbr.R4", field]
    assert fake.requests == []


def test_needs_the_verifier_and_a_good_timeout(fake: Fake) -> None:
    """Both are checked before any request."""
    got = refused(lambda: fake.exchange({"code_verifier": "short"}))
    assert got == ["invalid_argument", "govbr.R3", "codeVerifier"]
    got = refused(lambda: fake.exchange(timeout=0))
    assert got == ["invalid_argument", "C-NET-2", "timeout"]
    assert fake.requests == []


@pytest.mark.parametrize(
    ("status", "expected"),
    [
        (201, ["upstream", "govbr.R5", None]),
        (400, ["invalid_input", "govbr.R5", "code"]),
        (401, ["auth", "govbr.R5", None]),
        (403, ["auth", "govbr.R5", None]),
        (404, ["upstream", "govbr.R5", None]),
        (429, ["rate_limited", "C-ERR-2", None]),
        (503, ["upstream", "govbr.R5", None]),
    ],
)
def test_maps_the_status_with_no_retry(
    fake: Fake,
    status: int,
    expected: list[str | None],
) -> None:
    """Each status of the token address gives its kind, after one request (govbr.R5)."""
    fake.token = Answer(status)
    assert refused(fake.exchange) == expected
    assert len(fake.requests) == 1


def test_follows_no_redirect(fake: Fake) -> None:
    """The code goes to the issuer only (govbr.R5)."""
    fake.token = Answer(307, headers={"location": f"{fake.issuer}elsewhere"})
    assert refused(fake.exchange) == ["upstream", "govbr.R5", None]
    assert len(fake.requests) == 1


LONE = '{"id_token":"x","y":"\\ud800"}'  # DEC-801


@pytest.mark.parametrize("body", ["", "null", "[]", "{}", '{"id_token":1}', LONE])
def test_refuses_the_token_reply(fake: Fake, body: str) -> None:
    """A reply of the wrong shape is upstream (govbr.R5)."""
    fake.token = Answer(body=body)
    assert refused(fake.exchange) == ["upstream", "govbr.R5", None]


def test_refuses_a_reply_over_1_mib(fake: Fake) -> None:
    """Each reply has at most 1 MiB, to the byte (govbr.R5)."""
    good = fake.token.body
    assert isinstance(good, str)
    fake.token = Answer(body=good.ljust(MIB))
    assert fake.exchange().sub == ID_CLAIM
    fake.token = Answer(body=good.ljust(MIB + 1))
    assert refused(fake.exchange) == ["upstream", "C-ERR-2", None]


def test_raises_upstream_when_the_key_address_fails(fake: Fake) -> None:
    """The keys need a 200 too (govbr.R5)."""
    fake.jwk = Answer(500)
    assert refused(fake.exchange) == ["upstream", "govbr.R5", None]


def test_a_broken_reply_leaves_no_token_in_the_error(fake: Fake) -> None:
    """The errors a cut or undecodable body starts from hold the body (govbr.R8)."""
    good = fake.token.body
    assert isinstance(good, str)
    fake.token = Answer(body=good.encode() + b"\xff")
    assert refused(fake.exchange) == ["upstream", "C-ERR-2", None]
    fake.token = Answer(body=good, headers={"content-length": str(len(good) + 1)})
    assert refused(fake.exchange) == ["network", "C-ERR-2", None]


def test_raises_network_when_nothing_listens() -> None:
    """A refused connection is network (C-ERR-2)."""
    call = Fake(issuer="http://127.0.0.1:1/").exchange
    assert refused(call) == ["network", "C-ERR-2", None]
