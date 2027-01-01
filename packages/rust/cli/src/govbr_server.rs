//! `brasili govbr-server`: a fake of the gov.br login, for the tests of a program that uses it
//! (`govbr.R9`, DEC-602). It runs on this computer only, keeps everything in memory, signs with a key
//! made at each start, and knows one client and one person, both invented. It never prints what it
//! receives.

use crate::{http, output};

use aws_lc_rs::digest::{SHA256, digest};
use aws_lc_rs::encoding::{AsDer, PublicKeyX509Der};
use aws_lc_rs::rand::{SystemRandom, fill};
use aws_lc_rs::rsa::{KeyPair, KeySize};
use aws_lc_rs::signature::{KeyPair as _, RSA_PKCS1_SHA256};
use aws_lc_rs::{error::Unspecified, hmac};
use base64::Engine as _;
use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use clap::builder::PossibleValuesParser;
use clap::{Arg, ArgMatches, Command, value_parser};
use http::Request;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::io;
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::process::ExitCode;
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant, SystemTime};

const FAILED: u8 = 1;
const CLIENT_ID: &str = "cliente-de-teste.invalid";
const CLIENT_WORD: &str = "segredo-de-teste-sem-valor";
/// The CPF of the invented person.
const PERSON: &str = "00000000191";
const KEY_ID: &str = "rsa1";
/// How long a code and a token live.
const LIFE: Duration = Duration::from_secs(60);
const FAULTS: [&str; 8] = [
    "wrong-nonce",
    "wrong-audience",
    "wrong-issuer",
    "expired",
    "alg-none",
    "hs256",
    "unknown-kid",
    "changed-signature",
];

/// The `govbr-server` command: `govbr-server [--port PORT] [--fault NAME]`.
#[must_use]
pub fn command() -> Command {
    Command::new("govbr-server")
        .about("Run a fake of the gov.br login on this computer, for tests: no real person")
        .after_help(
            "It listens on 127.0.0.1 only and forgets everything when it stops. \
             It prints its issuer, then the id and the secret of the only client it takes: never \
             give it a real credential. There is no login page: /authorize sends the browser \
             straight back, and the person is always the same invented one.",
        )
        .arg(
            Arg::new("port")
                .long("port")
                .default_value("8080")
                .value_parser(value_parser!(u16))
                .help("The port to listen on; 0 picks a free one"),
        )
        .arg(
            Arg::new("fault")
                .long("fault")
                .value_name("NAME")
                .value_parser(PossibleValuesParser::new(FAULTS))
                .help("Send this bad token at each login, to test that your program refuses it"),
        )
}

/// Runs `govbr-server` until the process stops. The issuer goes to stdout when it is ready.
#[must_use]
pub fn run(matches: &ArgMatches) -> ExitCode {
    let port = matches.get_one::<u16>("port").copied().unwrap_or_default();
    let fault = matches.get_one::<String>("fault").cloned();
    let bound = TcpListener::bind((Ipv4Addr::LOCALHOST, port))
        .and_then(|listener| listener.local_addr().map(|address| (listener, address)))
        .and_then(|bound| new_key().map(|key| (bound, key)).map_err(io::Error::other));
    match bound {
        Ok(((listener, address), key)) => {
            eprintln!(
                "SIMULATOR of the gov.br login, for tests: no real person and no real login. Ctrl+C stops it."
            );
            let issuer = format!("http://{address}/");
            output::line(&format!("{issuer}\n{CLIENT_ID}\n{CLIENT_WORD}")).unwrap_or_else(|| {
                let provider = Mutex::new(Provider::new(issuer, fault.unwrap_or_default(), key));
                http::serve(&listener, move |stream| attend(stream, &provider))
            })
        }
        Err(error) => {
            eprintln!("brasili: cannot listen on port {port}: {error}");
            ExitCode::from(FAILED)
        }
    }
}

fn new_key() -> Result<KeyPair, Unspecified> {
    KeyPair::generate(KeySize::Rsa2048)
}

/// One request, one answer.
fn attend(mut stream: TcpStream, provider: &Mutex<Provider>) {
    let request = http::read(&mut stream);
    let answer = request.as_ref().map_or_else(
        || invalid("A requisição não é HTTP, passa de 1 MiB, vem de uma página web ou usa um Host que não é deste computador."),
        |request| {
            provider
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .answer(request, Instant::now())
        },
    );
    let body = answer.body.to_string();
    let headers = format!(
        "{}Content-Type: application/json\r\nContent-Length: {}\r\n",
        answer.headers,
        body.len()
    );
    http::send(&mut stream, answer.status, &headers, &body);
    if request.is_none() {
        http::drain(&mut stream);
    }
}

/// The status line, the headers of its own and the JSON of an answer.
struct Answer {
    status: &'static str,
    headers: String,
    body: Value,
}

impl Answer {
    const fn new(status: &'static str, body: Value) -> Self {
        Self {
            status,
            headers: String::new(),
            body,
        }
    }
}

fn invalid(detail: &str) -> Answer {
    let body = json!({ "error": "invalid_request", "error_description": detail });
    Answer::new("400 Bad Request", body)
}

fn unknown_client() -> Answer {
    Answer {
        headers: "WWW-Authenticate: Basic\r\n".to_owned(),
        ..Answer::new("401 Unauthorized", json!({ "error": "invalid_client" }))
    }
}

/// What `/authorize` keeps for `/token`.
struct Login {
    redirect_uri: String,
    nonce: String,
    challenge: String,
    at: Instant,
}

/// The login server: its name, the bad token it sends (or empty), its key, and the logins by code.
struct Provider {
    issuer: String,
    fault: String,
    key: KeyPair,
    logins: HashMap<String, Login>,
}

impl Provider {
    fn new(issuer: String, fault: String, key: KeyPair) -> Self {
        Self {
            issuer,
            fault,
            key,
            logins: HashMap::new(),
        }
    }

    fn answer(&mut self, request: &Request, now: Instant) -> Answer {
        self.logins
            .retain(|_, login| now.duration_since(login.at) <= LIFE);
        let path: Vec<&str> = request.path.iter().map(String::as_str).collect();
        match (request.method.as_str(), &path[..]) {
            ("GET", [".well-known", "openid-configuration"]) => {
                Answer::new("200 OK", self.configuration())
            }
            ("GET", ["authorize"]) => self.authorize(request, now),
            ("POST", ["token"]) => self.token(request),
            ("GET", ["jwk"]) => Answer::new("200 OK", self.keys()),
            _ => Answer::new("404 Not Found", json!({ "error": "not_found" })),
        }
    }

    fn configuration(&self) -> Value {
        let issuer = &self.issuer;
        json!({
            "issuer": issuer,
            "authorization_endpoint": format!("{issuer}authorize"),
            "token_endpoint": format!("{issuer}token"),
            "jwks_uri": format!("{issuer}jwk"),
            "response_types_supported": ["code"],
            "grant_types_supported": ["authorization_code"],
            "subject_types_supported": ["public"],
            "id_token_signing_alg_values_supported": ["RS256"],
            "token_endpoint_auth_methods_supported": ["client_secret_basic"],
            "code_challenge_methods_supported": ["S256"],
        })
    }

    fn keys(&self) -> Value {
        let public = self.key.public_key();
        json!({ "keys": [{
            "kty": "RSA", "kid": KEY_ID, "use": "sig", "alg": "RS256",
            "n": b64(public.modulus().big_endian_without_leading_zero()),
            "e": b64(public.exponent().big_endian_without_leading_zero()),
        }] })
    }

    /// Checks the parameters of `govbr.R2` and sends the browser back with a code.
    fn authorize(&mut self, request: &Request, now: Instant) -> Answer {
        let query = Form::new(&request.query);
        if query.get("client_id") != CLIENT_ID {
            return unknown_client();
        }
        let (redirect_uri, nonce) = (query.get("redirect_uri"), query.get("nonce"));
        let challenge = query.get("code_challenge");
        let digest = URL_SAFE_NO_PAD.decode(challenge);
        let checks = [
            ("response_type", query.get("response_type") == "code"),
            (
                "scope",
                query.get("scope").split(' ').any(|s| s == "openid"),
            ),
            ("redirect_uri", is_redirect(redirect_uri)),
            ("nonce", !nonce.trim().is_empty()),
            ("state", !query.get("state").trim().is_empty()),
            (
                "code_challenge",
                digest.is_ok_and(|bytes| bytes.len() == 32),
            ),
            (
                "code_challenge_method",
                query.get("code_challenge_method") == "S256",
            ),
        ];
        if let Some((name, _)) = checks.iter().find(|(_, good)| !good) {
            return invalid(&format!("O parâmetro {name} falta ou não serve."));
        }
        let mut code = [0; 32];
        // aws-lc stops the process when the system has no random bytes to give.
        _ = fill(&mut code);
        let code = b64(code);
        // The state goes back as it came, still encoded.
        let mut sent = request.query.split('&');
        let state = sent.find(|pair| pair.starts_with("state="));
        let state = state.unwrap_or_default();
        let mark = if redirect_uri.contains('?') { '&' } else { '?' };
        let headers = format!("Location: {redirect_uri}{mark}code={code}&{state}\r\n");
        let login = Login {
            redirect_uri: redirect_uri.to_owned(),
            nonce: nonce.to_owned(),
            challenge: challenge.to_owned(),
            at: now,
        };
        self.logins.insert(code, login);
        Answer {
            headers,
            ..Answer::new("302 Found", json!({}))
        }
    }

    /// Trades a code for the ID token. A code goes away at its first use, good or not.
    fn token(&mut self, request: &Request) -> Answer {
        let credential = STANDARD.encode(format!("{CLIENT_ID}:{CLIENT_WORD}"));
        if request.authorization != format!("Basic {credential}") {
            return unknown_client();
        }
        let form = Form::new(&String::from_utf8_lossy(&request.body));
        let challenge = b64(digest(&SHA256, form.get("code_verifier").as_bytes()));
        let login = self.logins.remove(form.get("code")).filter(|login| {
            form.get("grant_type") == "authorization_code"
                && login.redirect_uri == form.get("redirect_uri")
                && login.challenge == challenge
        });
        login.map_or_else(
            || Answer::new("400 Bad Request", json!({ "error": "invalid_grant" })),
            |login| {
                let body = json!({
                    "access_token": "token-de-teste-sem-valor", "token_type": "Bearer",
                    "expires_in": LIFE.as_secs(), "id_token": self.id_token(&login.nonce),
                });
                Answer::new("200 OK", body)
            },
        )
    }

    /// The ID token of the invented person, with the fault the user asked for.
    fn id_token(&self, nonce: &str) -> String {
        let fault = self.fault.as_str();
        let or = |name, bad, good| if fault == name { bad } else { good };
        let now = SystemTime::UNIX_EPOCH.elapsed().unwrap_or_default();
        let made = if fault == "expired" {
            now.saturating_sub(LIFE * 2)
        } else {
            now
        };
        let claims = json!({
            "iss": or("wrong-issuer", "https://emissor-errado.invalid/", self.issuer.as_str()),
            "aud": or("wrong-audience", "outro-cliente.invalid", CLIENT_ID),
            "nonce": or("wrong-nonce", "outro-nonce", nonce),
            "sub": PERSON,
            "preferred_username": PERSON,
            "name": "Pessoa de Teste",
            "email": "pessoa.de.teste@example.com",
            "email_verified": "true",
            "amr": ["passwd"],
            "reliability_info": { "level": "gold" },
            "iat": made.as_secs(),
            "exp": (made + LIFE).as_secs(),
        });
        let header = json!({
            "alg": or("alg-none", "none", or("hs256", "HS256", "RS256")),
            "kid": or("unknown-kid", "rsa2", KEY_ID),
        });
        let input = format!("{}.{}", b64(header.to_string()), b64(claims.to_string()));
        let signature = match fault {
            "alg-none" => Vec::new(),
            // The public key as the secret: a program that takes the algorithm from the token falls for it.
            "hs256" => {
                let secret = hmac::Key::new(hmac::HMAC_SHA256, self.public_pem().as_bytes());
                hmac::sign(&secret, input.as_bytes()).as_ref().to_vec()
            }
            _ => self.signature(&input, fault == "changed-signature"),
        };
        format!("{input}.{}", b64(signature))
    }

    fn signature(&self, input: &str, changed: bool) -> Vec<u8> {
        let mut signature = vec![0; self.key.public_modulus_len()];
        let random = SystemRandom::new();
        // A signature that failed stays all zeros, and no program takes it.
        _ = self
            .key
            .sign(&RSA_PKCS1_SHA256, &random, input.as_bytes(), &mut signature);
        if changed {
            signature.reverse();
        }
        signature
    }

    fn public_pem(&self) -> String {
        let der: Result<PublicKeyX509Der<'_>, _> = self.key.public_key().as_der();
        let text = der.map(|der| STANDARD.encode(der.as_ref()));
        let text = text.unwrap_or_default();
        let lines = text.as_bytes().chunks(64).map(String::from_utf8_lossy);
        let lines = lines.collect::<Vec<_>>().join("\n");
        format!("-----BEGIN PUBLIC KEY-----\n{lines}\n-----END PUBLIC KEY-----\n")
    }
}

fn b64(bytes: impl AsRef<[u8]>) -> String {
    URL_SAFE_NO_PAD.encode(bytes)
}

/// Whether the browser may go back to this address: `http://` on this computer, by the two names a
/// test program uses. A `#` would swallow the code.
fn is_redirect(url: &str) -> bool {
    !url.contains('#') && http::local(url).is_some_and(|(host, ..)| host != "[::1]")
}

/// The fields of a form or a query, where a `+` is a space.
struct Form(Vec<(String, String)>);

impl Form {
    fn new(text: &str) -> Self {
        Self(http::pairs(&text.replace('+', " ")))
    }

    /// The value of a field, or empty.
    fn get(&self, name: &str) -> &str {
        let field = self.0.iter().find(|(own, _)| own == name);
        field.map_or("", |(_, value)| value)
    }
}

#[cfg(test)]
mod tests;
