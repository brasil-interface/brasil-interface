//! The server the client talks to, the tokens it sends, and the requests of the tests.

use std::error::Error;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpListener;
use std::sync::mpsc::{self, Receiver};
use std::sync::{Arc, LazyLock, Mutex, PoisonError};
use std::thread;

use aws_lc_rs::rand::SystemRandom;
use aws_lc_rs::rsa::{KeyPair, KeySize};
use aws_lc_rs::signature::{KeyPair as _, RSA_PKCS1_SHA256, RsaEncoding};
use base64::Engine as _;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use brasil_interface_apis::govbr::{
    AuthorizationRequest, ExchangeRequest, GovbrSession, exchange_code,
};
use brasil_interface_apis::{ApiError, ApiErrorKind};
use jsonwebtoken::get_current_timestamp as now;
use serde_json::{Value, json};

pub type TestResult = Result<(), Box<dyn Error>>;

pub const VERIFIER: &str = "invented-verifier-0123456789-0123456789-abcdef";
pub const CLIENT: &str = "test-client.example";
pub const ID_CLAIM: &str = "00000000191";
pub const SECRETS: [&str; 7] = [
    "invented-secret",
    "invented-code",
    VERIFIER,
    "state-1",
    "nonce-1",
    ID_CLAIM,
    "eyJ",
];
pub const R6: (ApiErrorKind, &str, Option<&str>) = (ApiErrorKind::Upstream, "govbr.R6", None);
pub const R5: (ApiErrorKind, &str, Option<&str>) = (ApiErrorKind::Upstream, "govbr.R5", None);

pub static KEY: LazyLock<KeyPair> = LazyLock::new(new_key);
pub static OTHER: LazyLock<KeyPair> = LazyLock::new(new_key);

pub fn new_key() -> KeyPair {
    KeyPair::generate(KeySize::Rsa2048).expect("a key")
}

pub fn b64(bytes: impl AsRef<[u8]>) -> String {
    URL_SAFE_NO_PAD.encode(bytes)
}

pub fn jwk(key: &KeyPair) -> Value {
    let public = key.public_key();
    json!({
        "kty": "RSA", "kid": "rsa1", "use": "sig", "alg": "RS256",
        "n": b64(public.modulus().big_endian_without_leading_zero()),
        "e": b64(public.exponent().big_endian_without_leading_zero()),
    })
}

/// `base` with the members of `change`. A null removes one.
pub fn with(mut base: Value, change: &Value) -> Value {
    for (name, value) in change.as_object().into_iter().flatten() {
        base[name] = value.clone();
    }
    if let Some(members) = base.as_object_mut() {
        members.retain(|_, value| !value.is_null());
    }
    base
}

pub fn input(header: &Value, claims: &Value) -> String {
    let header = with(json!({ "alg": "RS256", "kid": "rsa1" }), header);
    format!("{}.{}", b64(header.to_string()), b64(claims.to_string()))
}

pub fn signed_by(
    key: &KeyPair,
    padding: &'static dyn RsaEncoding,
    header: &Value,
    claims: &Value,
) -> String {
    let input = input(header, claims);
    let mut signature = vec![0; key.public_modulus_len()];
    key.sign(
        padding,
        &SystemRandom::new(),
        input.as_bytes(),
        &mut signature,
    )
    .expect("a signature");
    format!("{input}.{}", b64(signature))
}

pub fn signed(claims: &Value) -> String {
    signed_by(&KEY, &RSA_PKCS1_SHA256, &json!({}), claims)
}

pub type Raw = (u16, String, String);

/// The server: what it answers at `/token` and `/jwk`, and the requests it got.
pub struct Server {
    pub issuer: String,
    replies: Arc<Mutex<(Raw, Raw)>>,
    pub requests: Receiver<(String, String)>,
}

impl Server {
    pub fn start() -> Result<Self, Box<dyn Error>> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let issuer = format!("http://{}/", listener.local_addr()?);
        let keys = json!({ "keys": [jwk(&KEY)] }).to_string();
        let replies = (
            (200, String::new(), "{}".into()),
            (200, String::new(), keys),
        );
        let replies = Arc::new(Mutex::new(replies));
        let (sender, requests) = mpsc::channel();
        let shared = Arc::clone(&replies);
        thread::spawn(move || {
            for mut stream in listener.incoming().flatten() {
                let mut reader = BufReader::new(&stream);
                let (mut head, mut length) = (String::new(), 0);
                loop {
                    let start = head.len();
                    if reader.read_line(&mut head).unwrap_or_default() <= 2 {
                        break;
                    }
                    let line = head[start..].to_ascii_lowercase();
                    if let Some(size) = line.strip_prefix("content-length:") {
                        length = size.trim().parse().unwrap_or_default();
                    }
                }
                let mut body = vec![0; length];
                _ = reader.read_exact(&mut body);
                let (token, keys) = shared
                    .lock()
                    .unwrap_or_else(PoisonError::into_inner)
                    .clone();
                let (status, headers, text) = if head.starts_with("GET /jwk ") {
                    keys
                } else {
                    token
                };
                _ = sender.send((head, String::from_utf8_lossy(&body).into_owned()));
                _ = write!(
                    stream,
                    "HTTP/1.1 {status} x\r\n{headers}Content-Length: {}\r\nConnection: close\r\n\r\n{text}",
                    text.len()
                );
            }
        });
        let server = Self {
            issuer,
            replies,
            requests,
        };
        server.serve(&signed(&server.claims(&json!({}))));
        Ok(server)
    }

    pub fn token_reply(&self, status: u16, headers: &str, body: &str) {
        self.replies
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .0 = (status, headers.into(), body.into());
    }

    pub fn jwk_reply(&self, status: u16, body: &str) {
        self.replies
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .1 = (status, String::new(), body.into());
    }

    pub fn serve(&self, token: &str) {
        let body = json!({ "access_token": "invented", "id_token": token });
        self.token_reply(200, "", &body.to_string());
    }

    pub fn claims(&self, change: &Value) -> Value {
        let base = json!({
            "iss": self.issuer, "aud": CLIENT, "sub": ID_CLAIM, "nonce": "nonce-1", "exp": now() + 60,
        });
        with(base, change)
    }

    pub fn request(&self) -> ExchangeRequest {
        ExchangeRequest {
            client_id: CLIENT.into(),
            client_secret: "invented-secret".into(),
            redirect_uri: "https://app.example/back".into(),
            code: "invented-code".into(),
            state: "state-1".into(),
            expected_state: "state-1".into(),
            expected_nonce: "nonce-1".into(),
            code_verifier: VERIFIER.into(),
            issuer: Some(self.issuer.clone()),
        }
    }

    pub fn exchange(&self) -> Result<GovbrSession, ApiError> {
        exchange_code(&self.request())
    }

    pub fn count(&self) -> usize {
        self.requests.try_iter().count()
    }
}

/// Kind, rule and field of the error, after a check that nothing secret is in it (`govbr.R8`).
pub fn failure<T>(
    outcome: Result<T, ApiError>,
) -> (ApiErrorKind, &'static str, Option<&'static str>) {
    let error = outcome.err().expect("an error");
    assert!(error.source().is_none());
    let shown = format!("{error} {error:?}");
    assert!(!SECRETS.iter().any(|secret| shown.contains(secret)));
    (error.kind, error.rule, error.field)
}

pub fn login() -> AuthorizationRequest {
    AuthorizationRequest {
        client_id: CLIENT.into(),
        redirect_uri: "https://app.example/back?a=1&b=2".into(),
        state: "state-1".into(),
        nonce: "nonce-1".into(),
        code_verifier: VERIFIER.into(),
        ..AuthorizationRequest::default()
    }
}
