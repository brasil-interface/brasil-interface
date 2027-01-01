//! gov.br Login Único (`govbr.R1`-`govbr.R8`), for public bodies only: a production credential needs
//! an official government domain.

use std::fmt;

use aws_lc_rs::digest::{SHA256, digest};
use base64::Engine as _;
use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use jsonwebtoken::jwk::Jwk;
use jsonwebtoken::{Algorithm, DecodingKey, Validation, decode, decode_header};
use serde_json::{Map, Value};

use crate::http::{Client, Form, MEBIBYTE, Reply};
use crate::strict_json;
use crate::text::percent_encoded;
use crate::{ApiError, ApiErrorKind, ClientOptions};

/// The issuer of real logins, and the default.
pub const PRODUCTION_ISSUER: &str = "https://sso.acesso.gov.br/";
/// The issuer of the gov.br test environment.
pub const STAGING_ISSUER: &str = "https://sso.staging.acesso.gov.br/";
/// The scope of a login when none is given.
pub const DEFAULT_SCOPE: &str =
    "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken";

const AUTHORIZATION_URL: &str = "govbr.authorizationUrl";
const EXCHANGE_CODE: &str = "govbr.exchangeCode";

type Claims = Map<String, Value>;

/// The input of [`authorization_url`]. Its printed form hides `state`, `nonce` and `code_verifier`.
#[derive(Clone, Default, PartialEq, Eq)]
pub struct AuthorizationRequest {
    /// The client id that gov.br gave.
    pub client_id: String,
    /// The address gov.br sends the user back to.
    pub redirect_uri: String,
    /// New and random for each login. Keep it in the user's session.
    pub state: String,
    /// New and random for each login. Keep it in the user's session.
    pub nonce: String,
    /// New and random for each login, 43 to 128 characters (`govbr.R3`). Keep it in the user's session.
    pub code_verifier: String,
    /// The default is [`DEFAULT_SCOPE`]. Must include `openid`.
    pub scope: Option<String>,
    /// [`PRODUCTION_ISSUER`] (the default), [`STAGING_ISSUER`], or `http://127.0.0.1:<port>/` for the
    /// fake server.
    pub issuer: Option<String>,
}

impl fmt::Debug for AuthorizationRequest {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("AuthorizationRequest")
            .field("client_id", &self.client_id)
            .field("redirect_uri", &self.redirect_uri)
            .field("scope", &self.scope)
            .field("issuer", &self.issuer)
            .finish_non_exhaustive()
    }
}

/// The input of [`exchange_code`]. Its printed form shows only the client id and the two addresses.
#[derive(Clone, Default, PartialEq, Eq)]
pub struct ExchangeRequest {
    /// The client id that gov.br gave.
    pub client_id: String,
    /// The client secret that gov.br gave.
    pub client_secret: String,
    /// The same `redirect_uri` as in [`AuthorizationRequest`].
    pub redirect_uri: String,
    /// The `code` that came back to `redirect_uri`.
    pub code: String,
    /// The `state` that came back to `redirect_uri`.
    pub state: String,
    /// The `state` kept in the user's session.
    pub expected_state: String,
    /// The `nonce` kept in the user's session.
    pub expected_nonce: String,
    /// The `code_verifier` kept in the user's session.
    pub code_verifier: String,
    /// As in [`AuthorizationRequest`].
    pub issuer: Option<String>,
}

impl fmt::Debug for ExchangeRequest {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ExchangeRequest")
            .field("client_id", &self.client_id)
            .field("redirect_uri", &self.redirect_uri)
            .field("issuer", &self.issuer)
            .finish_non_exhaustive()
    }
}

/// Who logged in. An optional value that gov.br did not send is `None`. Its printed form shows only
/// the issuer.
#[derive(Clone, PartialEq, Eq)]
pub struct GovbrSession {
    /// The CPF, as gov.br sent it.
    pub sub: String,
    /// The issuer, with its final slash.
    pub issuer: String,
    /// Seconds since 1970 when the ID token ends.
    pub expires_at: u64,
    /// The name.
    pub name: Option<String>,
    /// The email address.
    pub email: Option<String>,
    /// Whether gov.br checked the email address.
    pub email_verified: Option<bool>,
    /// How the user logged in, e.g. `passwd`.
    pub amr: Option<Vec<String>>,
    /// The account level, e.g. `gold`.
    pub level: Option<String>,
}

impl fmt::Debug for GovbrSession {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("GovbrSession")
            .field("issuer", &self.issuer)
            .finish_non_exhaustive()
    }
}

/// The address of the gov.br login page, with PKCE (`govbr.R2`, `govbr.R3`).
///
/// # Errors
///
/// `InvalidArgument` for an issuer that is not one of the three, a blank value, a scope without
/// `openid`, or a `code_verifier` of the wrong form.
pub fn authorization_url(request: &AuthorizationRequest) -> Result<String, ApiError> {
    let bad = |field, rule, message| bad_argument(AUTHORIZATION_URL, field, rule, message);
    let issuer = issuer_of(AUTHORIZATION_URL, request.issuer.as_deref())?;
    let scope = request.scope.as_deref().unwrap_or(DEFAULT_SCOPE);
    require_text(
        AUTHORIZATION_URL,
        "govbr.R2",
        &[
            ("clientId", &request.client_id),
            ("redirectUri", &request.redirect_uri),
            ("state", &request.state),
            ("nonce", &request.nonce),
        ],
    )?;
    if !scope.split(' ').any(|word| word == "openid") {
        return Err(bad("scope", "govbr.R2", "scope must include openid"));
    }
    require_verifier(AUTHORIZATION_URL, &request.code_verifier)?;
    let challenge = URL_SAFE_NO_PAD.encode(digest(&SHA256, request.code_verifier.as_bytes()));
    let query = form_of(&[
        ("response_type", "code"),
        ("client_id", &request.client_id),
        ("scope", scope),
        ("redirect_uri", &request.redirect_uri),
        ("nonce", &request.nonce),
        ("state", &request.state),
        ("code_challenge", &challenge),
        ("code_challenge_method", "S256"),
    ]);
    Ok(format!("{issuer}authorize?{query}"))
}

/// Trades the code for the ID token, checks the token and returns who logged in, with the default
/// options.
///
/// # Errors
///
/// As [`exchange_code_with`].
pub fn exchange_code(request: &ExchangeRequest) -> Result<GovbrSession, ApiError> {
    exchange_code_with(request, ClientOptions::default())
}

/// Trades the code for the ID token (`govbr.R5`), checks the token (`govbr.R6`) and returns who
/// logged in. A code works once, so nothing is tried again.
///
/// # Errors
///
/// `InvalidArgument` for a bad argument or option, `base_url` included: the address comes from the
/// issuer. `InvalidInput` for a `state` of another session or a code that gov.br refused, `Auth` for
/// a refused client, `RateLimited`, `Network`, `Timeout`, and `Upstream` for any other reply and for
/// a token that fails a check.
pub fn exchange_code_with(
    request: &ExchangeRequest,
    options: ClientOptions,
) -> Result<GovbrSession, ApiError> {
    let issuer = issuer_of(EXCHANGE_CODE, request.issuer.as_deref())?;
    require_text(
        EXCHANGE_CODE,
        "govbr.R4",
        &[
            ("clientId", &request.client_id),
            ("clientSecret", &request.client_secret),
            ("redirectUri", &request.redirect_uri),
            ("code", &request.code),
            ("state", &request.state),
            ("expectedState", &request.expected_state),
            ("expectedNonce", &request.expected_nonce),
        ],
    )?;
    require_verifier(EXCHANGE_CODE, &request.code_verifier)?;
    if options.base_url.is_some() {
        let message = "baseUrl is not an option here: use issuer";
        return Err(bad_argument(EXCHANGE_CODE, "baseUrl", "govbr.R1", message));
    }
    let client = Client::new(EXCHANGE_CODE, &issuer, options)?;
    if request.state != request.expected_state {
        let message = "state is not the one of this session";
        return Err(bad_input("state", "govbr.R4", message));
    }
    let credential = format!("{}:{}", request.client_id, request.client_secret);
    let form = Form {
        headers: vec![
            ("accept", "application/json".to_owned()),
            (
                "content-type",
                "application/x-www-form-urlencoded".to_owned(),
            ),
            (
                "authorization",
                format!("Basic {}", STANDARD.encode(credential)),
            ),
        ],
        body: form_of(&[
            ("grant_type", "authorization_code"),
            ("code", &request.code),
            ("redirect_uri", &request.redirect_uri),
            ("code_verifier", &request.code_verifier),
        ]),
    };
    let reply = client.send("/token", Some(&form), MEBIBYTE);
    let reply = reply.map_err(|(error, _)| error)?;
    match reply.status {
        400 => return Err(bad_input("code", "govbr.R5", "gov.br refused the code")),
        401 | 403 => {
            let message = format!("HTTP {}", reply.status);
            let kind = ApiErrorKind::Auth;
            return Err(ApiError::new(kind, EXCHANGE_CODE, "govbr.R5", message));
        }
        _ => {}
    }
    let reply = object_of(&reply)?;
    let token = reply.get("id_token").and_then(Value::as_str);
    let token = token.ok_or_else(|| rejected("govbr.R5", "the reply has no id_token"))?;
    let keys = client.send("/jwk", None, MEBIBYTE);
    let keys = object_of(&keys.map_err(|(error, _)| error)?)?;
    // The errors of the library can carry claims, so none goes on (govbr.R8).
    session_of(token, &keys, issuer, request)
        .ok_or_else(|| rejected("govbr.R6", "the id_token did not pass the checks"))
}

fn bad_argument(
    function: &'static str,
    field: &'static str,
    rule: &'static str,
    message: &str,
) -> ApiError {
    ApiError::refused(
        ApiErrorKind::InvalidArgument,
        function,
        field,
        rule,
        message,
    )
}

fn bad_input(field: &'static str, rule: &'static str, message: &str) -> ApiError {
    ApiError::refused(
        ApiErrorKind::InvalidInput,
        EXCHANGE_CODE,
        field,
        rule,
        message,
    )
}

fn rejected(rule: &'static str, message: impl Into<String>) -> ApiError {
    ApiError::new(ApiErrorKind::Upstream, EXCHANGE_CODE, rule, message)
}

/// The issuer with its final slash (`govbr.R1`).
fn issuer_of(function: &'static str, given: Option<&str>) -> Result<String, ApiError> {
    let given = given.unwrap_or(PRODUCTION_ISSUER);
    let root = given.strip_suffix('/').unwrap_or(given);
    let issuer = format!("{root}/");
    let is_local = root.strip_prefix("http://127.0.0.1:").is_some_and(|port| {
        // Written back, the number must be the same text: no sign and no leading zero.
        port.parse::<u16>()
            .is_ok_and(|number| number > 0 && number.to_string() == port)
    });
    if is_local || issuer == PRODUCTION_ISSUER || issuer == STAGING_ISSUER {
        return Ok(issuer);
    }
    let message = "issuer must be a gov.br issuer or http://127.0.0.1:<port>/";
    Err(bad_argument(function, "issuer", "govbr.R1", message))
}

fn require_text(
    function: &'static str,
    rule: &'static str,
    values: &[(&'static str, &str)],
) -> Result<(), ApiError> {
    match values.iter().find(|(_, value)| value.trim().is_empty()) {
        Some((field, _)) => Err(bad_argument(
            function,
            field,
            rule,
            &format!("{field} must not be blank"),
        )),
        None => Ok(()),
    }
}

fn require_verifier(function: &'static str, verifier: &str) -> Result<(), ApiError> {
    let known = |b: u8| b.is_ascii_alphanumeric() || b"-._~".contains(&b);
    if (43..=128).contains(&verifier.len()) && verifier.bytes().all(known) {
        return Ok(());
    }
    let message = "codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~";
    Err(bad_argument(function, "codeVerifier", "govbr.R3", message))
}

fn form_of(fields: &[(&str, &str)]) -> String {
    let pairs = fields
        .iter()
        .map(|(name, value)| format!("{name}={}", percent_encoded(value)));
    pairs.collect::<Vec<_>>().join("&")
}

/// The JSON object of a 200 reply, else `upstream` (`govbr.R5`).
fn object_of(reply: &Reply) -> Result<Map<String, Value>, ApiError> {
    if reply.status != 200 {
        return Err(rejected("govbr.R5", format!("HTTP {}", reply.status)));
    }
    // The error of the parser can quote the reply, so it does not go on (govbr.R8).
    strict_json::from_str_untyped(&reply.body)
        .map_err(|_| rejected("govbr.R5", "the reply is not a JSON object"))
}

/// The one RSA key for RS256 signatures with this name. The library's own search takes the first key
/// of the name, whatever it is for.
fn key_of(keys: &Map<String, Value>, key_id: &str) -> Option<Jwk> {
    let fits = |key: &&Value| {
        let absent_or = |name, wanted| key.get(name).is_none_or(|value| value == wanted);
        key.get("kid").is_some_and(|kid| kid == key_id)
            && key.get("kty").is_some_and(|kty| kty == "RSA")
            && absent_or("use", "sig")
            && absent_or("alg", "RS256")
    };
    let mut found = keys.get("keys")?.as_array()?.iter().filter(fits);
    let key = found.next().filter(|_| found.next().is_none())?;
    serde_json::from_value(key.clone()).ok()
}

/// Who logged in, when the token passes every check of `govbr.R6`. The library checks the signature,
/// the size of the key (2,048 bits or more), the algorithm, `exp`, `nbf`, `iss` and `aud`.
fn session_of(
    token: &str,
    keys: &Map<String, Value>,
    issuer: String,
    request: &ExchangeRequest,
) -> Option<GovbrSession> {
    let key_id = decode_header(token).ok()?.kid?;
    let key = DecodingKey::from_jwk(&key_of(keys, &key_id)?).ok()?;
    let mut checks = Validation::new(Algorithm::RS256);
    checks.set_required_spec_claims(&["exp", "iss", "aud"]);
    checks.set_issuer(&[&issuer]);
    checks.set_audience(&[&request.client_id]);
    checks.validate_nbf = true;
    checks.leeway = 0;
    // Without this, a token whose `exp` is the current second passes.
    checks.reject_tokens_expiring_in_less_than = 1;
    let claims = decode::<Claims>(token, &key, &checks).ok()?.claims;

    let text = |name| claims.get(name).and_then(Value::as_str);
    let sub = text("sub").filter(|sub| !sub.trim().is_empty())?;
    // The library also takes a list of issuers with the right one in it.
    let ours = text("iss") == Some(&issuer)
        && text("nonce") == Some(&request.expected_nonce)
        && (!claims.contains_key("azp") || text("azp") == Some(&request.client_id));
    let expires_at = claims.get("exp").and_then(Value::as_u64).filter(|_| ours)?;
    let owned = |name| text(name).map(str::to_owned);
    let level = claims
        .get("reliability_info")
        .and_then(|info| info.get("level"));
    Some(GovbrSession {
        sub: sub.to_owned(),
        expires_at,
        name: owned("name"),
        email: owned("email"),
        // The guide shows the text "true" where OpenID Connect has a boolean (govbr.R7).
        email_verified: match claims.get("email_verified") {
            Some(Value::Bool(verified)) => Some(*verified),
            Some(Value::String(verified)) => verified.parse().ok(),
            _ => None,
        },
        amr: claims
            .get("amr")
            .and_then(|amr| serde_json::from_value(amr.clone()).ok()),
        level: level.and_then(Value::as_str).map(str::to_owned),
        issuer,
    })
}
