# Copyright 2023-2026 Pietro Bondioli
"""gov.br Login Único (govbr.R1 to R8), for public bodies only.

A production credential needs an official government domain.
"""

import base64
import hashlib
import re
import time
import urllib.parse
from dataclasses import dataclass, field
from typing import Final, cast

import jwt

from brasil_interface_apis._text import trim
from brasil_interface_apis.errors import (
    ApiErrorKind,
    BrasilInterfaceApiError,
    bad_argument,
    bad_input,
)
from brasil_interface_apis.http import MEBIBYTE, Client, Reply, client_of, json_of, send

__all__ = [
    "DEFAULT_SCOPE",
    "PRODUCTION_ISSUER",
    "STAGING_ISSUER",
    "AuthorizationRequest",
    "ExchangeRequest",
    "GovbrSession",
    "authorization_url",
    "exchange_code",
]

PRODUCTION_ISSUER: Final = "https://sso.acesso.gov.br/"
STAGING_ISSUER: Final = "https://sso.staging.acesso.gov.br/"
DEFAULT_SCOPE: Final = "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken"
_LOCAL_ISSUER: Final = re.compile(r"http://127\.0\.0\.1:([1-9][0-9]{0,4})/")
_MAX_PORT: Final = 65_535
_VERIFIER: Final = re.compile(r"[A-Za-z0-9\-._~]{43,128}")
_SURROGATE: Final = re.compile(r"[\ud800-\udfff]")  # text that UTF-8 cannot carry
_OK: Final = 200
_BAD_REQUEST: Final = 400
_REFUSED_CLIENT: Final = (401, 403)


@dataclass(frozen=True, slots=True)
class AuthorizationRequest:
    """What `authorization_url` needs. Its repr hides the values of the user's session."""

    client_id: str
    redirect_uri: str
    state: str = field(repr=False)
    """New and random for each login. Keep it in the user's session."""
    nonce: str = field(repr=False)
    """New and random for each login. Keep it in the user's session."""
    code_verifier: str = field(repr=False)
    """New and random for each login, 43 to 128 characters (govbr.R3). Keep it in the session."""
    scope: str | None = DEFAULT_SCOPE
    """Must include `openid`."""
    issuer: str | None = PRODUCTION_ISSUER
    """PRODUCTION_ISSUER, STAGING_ISSUER, or `http://127.0.0.1:<port>/` for the fake server."""


@dataclass(frozen=True, slots=True)
class ExchangeRequest:
    """What `exchange_code` needs. Its repr hides the secret and the values of the session."""

    client_id: str
    client_secret: str = field(repr=False)
    redirect_uri: str
    code: str = field(repr=False)
    """The `code` that came back to `redirect_uri`."""
    state: str = field(repr=False)
    """The `state` that came back to `redirect_uri`."""
    expected_state: str = field(repr=False)
    """The `state` kept in the user's session."""
    expected_nonce: str = field(repr=False)
    """The `nonce` kept in the user's session."""
    code_verifier: str = field(repr=False)
    """The `code_verifier` kept in the user's session."""
    issuer: str | None = PRODUCTION_ISSUER
    """As in AuthorizationRequest."""


@dataclass(frozen=True, slots=True)
class GovbrSession:
    """Who logged in (govbr.R7). An optional value that gov.br did not send is None."""

    sub: str
    """The CPF, as gov.br sent it."""
    issuer: str
    expires_at: float
    """Seconds since 1970 when the ID token ends."""
    name: str | None
    email: str | None
    email_verified: bool | None
    amr: tuple[str, ...] | None
    level: str | None
    """The account level, e.g. `gold`."""


def _rejected(fn: str, rule: str, what: str) -> BrasilInterfaceApiError:
    """Return the upstream error for a reply or a token that breaks a rule."""
    return BrasilInterfaceApiError(ApiErrorKind.UPSTREAM, fn, f"{fn}: {what}", rule=rule)


def _require_request(fn: str, request: object, kind: type) -> None:
    """Raise invalid_argument for a request that is None or something else."""
    if not isinstance(request, kind):
        what = f"the request must be an {kind.__name__}"
        raise bad_argument(fn, "request", "C-OPT-2", what)


def _require_text(fn: str, rule: str, values: dict[str, str]) -> None:
    """Raise invalid_argument for the first value that is not text, or is blank."""
    for name, value in values.items():
        if not trim(value) or _SURROGATE.search(value):
            raise bad_argument(fn, name, rule, f"{name} must be text that is not blank")


def _require_verifier(fn: str, verifier: object) -> None:
    """Raise invalid_argument for a verifier outside govbr.R3."""
    if not isinstance(verifier, str) or _VERIFIER.fullmatch(verifier) is None:
        what = "codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~"
        raise bad_argument(fn, "codeVerifier", "govbr.R3", what)


def _issuer_of(fn: str, given: object) -> str:
    """Return the issuer with its final slash (govbr.R1)."""
    given = PRODUCTION_ISSUER if given is None else given
    issuer = f"{given}" if f"{given}".endswith("/") else f"{given}/"
    local = _LOCAL_ISSUER.fullmatch(issuer)
    if issuer in (PRODUCTION_ISSUER, STAGING_ISSUER) or (local and int(local[1]) <= _MAX_PORT):
        return issuer
    what = "issuer must be a gov.br issuer or http://127.0.0.1:<port>/"
    raise bad_argument(fn, "issuer", "govbr.R1", what)


def authorization_url(request: AuthorizationRequest, /) -> str:
    """Return the address of the gov.br login page, with PKCE (govbr.R2, govbr.R3)."""
    fn = "govbr.authorizationUrl"
    _require_request(fn, request, AuthorizationRequest)
    scope = DEFAULT_SCOPE if request.scope is None else request.scope
    root = _issuer_of(fn, request.issuer)
    values = {
        "clientId": request.client_id,
        "redirectUri": request.redirect_uri,
        "state": request.state,
        "nonce": request.nonce,
        "scope": scope,
    }
    _require_text(fn, "govbr.R2", values)
    if "openid" not in scope.split(" "):
        raise bad_argument(fn, "scope", "govbr.R2", "scope must include openid")
    _require_verifier(fn, request.code_verifier)
    digest = hashlib.sha256(request.code_verifier.encode()).digest()
    query = {
        "response_type": "code",
        "client_id": request.client_id,
        "scope": scope,
        "redirect_uri": request.redirect_uri,
        "nonce": request.nonce,
        "state": request.state,
        "code_challenge": base64.urlsafe_b64encode(digest).decode().rstrip("="),
        "code_challenge_method": "S256",
    }
    return f"{root}authorize?{urllib.parse.urlencode(query)}"


def exchange_code(
    request: ExchangeRequest,
    /,
    *,
    timeout: float = 10,
    user_agent: str | None = None,
) -> GovbrSession:
    """Trade the code for the ID token (R5), check the token (R6) and return who logged in."""
    fn = "govbr.exchangeCode"
    _require_request(fn, request, ExchangeRequest)
    root = _issuer_of(fn, request.issuer)
    values = {
        "clientId": request.client_id,
        "clientSecret": request.client_secret,
        "redirectUri": request.redirect_uri,
        "code": request.code,
        "state": request.state,
        "expectedState": request.expected_state,
        "expectedNonce": request.expected_nonce,
    }
    _require_text(fn, "govbr.R4", values)
    _require_verifier(fn, request.code_verifier)
    client = client_of(fn, root, None, timeout, user_agent)
    if request.state != request.expected_state:
        raise bad_input(fn, "state", "govbr.R4", "state is not the one of this session")
    token = _token_of(client, request)
    key_set = _object_of(fn, _ask(client, "/jwk"))
    claims = _verified(token, key_set, root, request.client_id)
    if claims is None or not _ours(claims, request):
        raise _rejected(fn, "govbr.R6", "the id_token did not pass the checks")
    return _session_of(claims, root)


def _ask(
    client: Client,
    path: str,
    body: str | None = None,
    headers: dict[str, str] | None = None,
) -> Reply:
    """Send one request, never again: a code works once (govbr.R5)."""
    try:
        return send(client, path, body, headers, MEBIBYTE)
    except BrasilInterfaceApiError as error:
        failure = error
    # What it came from can hold part of the reply, and so the token (govbr.R8).
    failure.__cause__ = failure.__context__ = None
    raise failure


def _token_of(client: Client, request: ExchangeRequest) -> str:
    """Return the ID token that the code gives (govbr.R5)."""
    fn = client.fn
    basic = base64.b64encode(f"{request.client_id}:{request.client_secret}".encode()).decode()
    form = {
        "grant_type": "authorization_code",
        "code": request.code,
        "redirect_uri": request.redirect_uri,
        "code_verifier": request.code_verifier,
    }
    headers = {
        "authorization": f"Basic {basic}",
        "content-type": "application/x-www-form-urlencoded",
    }
    reply = _ask(client, "/token", urllib.parse.urlencode(form), headers)
    if reply.status == _BAD_REQUEST:
        raise bad_input(fn, "code", "govbr.R5", "gov.br refused the code")
    if reply.status in _REFUSED_CLIENT:
        what = f"{fn}: HTTP {reply.status}"
        raise BrasilInterfaceApiError(ApiErrorKind.AUTH, fn, what, rule="govbr.R5")
    token = _object_of(fn, reply).get("id_token")
    if not isinstance(token, str):
        raise _rejected(fn, "govbr.R5", "the reply has no id_token")
    return token


def _object_of(fn: str, reply: Reply) -> dict[str, object]:
    """Return the JSON object of a 200 reply, or raise upstream (govbr.R5)."""
    if reply.status != _OK:
        raise _rejected(fn, "govbr.R5", f"HTTP {reply.status}")
    body = json_of(reply.text)
    if not isinstance(body, dict):
        raise _rejected(fn, "govbr.R5", "the reply is not a JSON object")
    return cast("dict[str, object]", body)


def _verified(
    token: str,
    key_set: dict[str, object],
    issuer: str,
    client_id: str,
) -> dict[str, object] | None:
    """Return the claims when PyJWT accepts the token with the key it names, else None (govbr.R6).

    None and not an error: the errors of PyJWT carry claims, and would stay as the context (R8).
    """
    try:
        kid = jwt.get_unverified_header(token).get("kid")
        [key] = [
            key
            for item in cast("list[object]", key_set["keys"])
            if isinstance(item, dict)
            and (key := cast("dict[str, object]", item)).get("kid") == kid
            and key.get("kty") == "RSA"
            and key.get("use", "sig") == "sig"
            and key.get("alg", "RS256") == "RS256"
        ]
        if kid is None:
            return None
        return jwt.decode(
            token,
            jwt.PyJWK(key),
            algorithms=["RS256"],
            audience=client_id,
            issuer=issuer,
            leeway=0,
            # iat and jti have no rule. PyJWT only warns about a short key unless told to enforce.
            options={
                "require": ["exp"],
                "verify_iat": False,
                "verify_jti": False,
                "enforce_minimum_key_length": True,
            },
        )
    # Not only PyJWTError: a key of the wrong shape raises the others.
    except (jwt.PyJWTError, AttributeError, KeyError, TypeError, ValueError):
        return None


def _ours(claims: dict[str, object], request: ExchangeRequest) -> bool:
    """Return whether the claims pass the checks of govbr.R6 that PyJWT does not make."""
    nbf = claims.get("nbf", 0)
    return (
        # PyJWT also takes "123" and true as a time, and cuts the fraction of nbf.
        type(claims["exp"]) in (int, float)
        and type(nbf) in (int, float)
        and cast("float", nbf) <= time.time()
        and trim(claims.get("sub")) != ""
        and claims.get("nonce") == request.expected_nonce
        and claims.get("azp", request.client_id) == request.client_id
    )


def _text_or_none(value: object) -> str | None:
    """Return an optional claim, or None when it is not text (govbr.R7)."""
    return value if isinstance(value, str) else None


def _session_of(claims: dict[str, object], issuer: str) -> GovbrSession:
    """Return the session of claims that passed every check (govbr.R7)."""
    verified = claims.get("email_verified")
    amr = claims.get("amr")
    ways = cast("list[object]", amr) if isinstance(amr, list) else [None]
    info = claims.get("reliability_info")
    level = cast("dict[str, object]", info).get("level") if isinstance(info, dict) else None
    return GovbrSession(
        sub=cast("str", claims["sub"]),
        issuer=issuer,
        expires_at=cast("float", claims["exp"]),
        name=_text_or_none(claims.get("name")),
        email=_text_or_none(claims.get("email")),
        # The guide shows the text "true" where OpenID Connect has a boolean.
        email_verified=(
            f"{verified}".lower() == "true"
            if isinstance(verified, bool) or verified in ("true", "false")
            else None
        ),
        amr=(tuple(cast("list[str]", ways)) if all(isinstance(way, str) for way in ways) else None),
        level=_text_or_none(level),
    )
