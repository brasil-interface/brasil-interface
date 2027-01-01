use super::{Answer, CLIENT_ID, CLIENT_WORD, FAULTS, LIFE, Provider, b64, new_key};
use crate::http::Request;

use aws_lc_rs::digest::{SHA256, digest};
use base64::Engine as _;
use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use serde_json::{Value, json};
use std::time::Instant;

const VERIFIER: &str = "invented-verifier-0123456789-0123456789-abcdef";
const BACK: &str = "http://localhost:3000/back";

fn provider(fault: &str) -> Provider {
    let issuer = "http://127.0.0.1:8080/".to_owned();
    Provider::new(issuer, fault.to_owned(), new_key().expect("a key"))
}

fn ask(method: &str, path: &str, query: &str, body: &str) -> Request {
    Request {
        method: method.to_owned(),
        path: path.split('/').map(str::to_owned).collect(),
        query: query.to_owned(),
        authorization: format!(
            "Basic {}",
            STANDARD.encode(format!("{CLIENT_ID}:{CLIENT_WORD}"))
        ),
        body: body.as_bytes().to_vec(),
    }
}

/// The query of a good login, with one parameter changed.
fn query(name: &str, value: &str) -> String {
    let challenge = b64(digest(&SHA256, VERIFIER.as_bytes()));
    let good = [
        ("response_type", "code"),
        ("client_id", CLIENT_ID),
        ("scope", "email+openid"),
        ("redirect_uri", BACK),
        ("nonce", "n"),
        ("state", "a%2Bb%26"),
        ("code_challenge", &challenge),
        ("code_challenge_method", "S256"),
    ];
    let pairs = good.map(|(own, good)| format!("{own}={}", if own == name { value } else { good }));
    pairs.join("&")
}

fn location(answer: &Answer) -> &str {
    let line = answer.headers.strip_prefix("Location: ");
    line.and_then(|line| line.strip_suffix("\r\n"))
        .expect("a place to go back to")
}

/// The form of `/token` for a new login.
fn form(provider: &mut Provider, now: Instant) -> String {
    let answer = provider.answer(&ask("GET", "authorize", &query("", ""), ""), now);
    let code = location(&answer).strip_prefix("http://localhost:3000/back?code=");
    let code = code.and_then(|rest| rest.strip_suffix("&state=a%2Bb%26"));
    let code = code.expect("a code and the same state");
    format!(
        "grant_type=authorization_code&code={code}&redirect_uri={BACK}&code_verifier={VERIFIER}"
    )
}

fn part(token: &str, index: usize) -> Value {
    let text = token.split('.').nth(index).expect("a part");
    let bytes = URL_SAFE_NO_PAD.decode(text).expect("base64url");
    serde_json::from_slice(&bytes).expect("JSON")
}

#[test]
fn each_parameter_of_a_login_is_checked() {
    let mut provider = provider("");
    let now = Instant::now();
    for (name, value) in [
        ("response_type", "token"),
        ("scope", "email+openid2"),
        ("redirect_uri", ""),
        ("redirect_uri", "https://localhost:3000/"),
        ("redirect_uri", "http://example.com:3000/"),
        ("redirect_uri", "http://[::1]:3000/"),
        ("redirect_uri", "http://localhost:3000/%23x"),
        ("redirect_uri", "http://localhost:3000/%0d%0aX:%20y"),
        ("nonce", "+"),
        ("state", ""),
        ("code_challenge", "abc"),
        ("code_challenge", "*"),
        ("code_challenge_method", "plain"),
    ] {
        let answer = provider.answer(&ask("GET", "authorize", &query(name, value), ""), now);
        assert_eq!(answer.status, "400 Bad Request", "{name}={value}");
        let detail = format!("O parâmetro {name} falta ou não serve.");
        assert_eq!(answer.body["error_description"], json!(detail));
    }
    let other = query("client_id", "a-real-client");
    let answer = provider.answer(&ask("GET", "authorize", &other, ""), now);
    assert_eq!(answer.status, "401 Unauthorized");
    assert!(provider.logins.is_empty());

    let back = query("redirect_uri", "http://127.0.0.1:3000/?a=1");
    let answer = provider.answer(&ask("GET", "authorize", &back, ""), now);
    assert_eq!(answer.status, "302 Found");
    assert!(location(&answer).starts_with("http://127.0.0.1:3000/?a=1&code="));
}

#[test]
fn a_code_works_once_for_60_seconds_with_its_own_address_and_verifier() {
    let mut provider = provider("");
    let now = Instant::now();
    let refused = json!({ "error": "invalid_grant" });
    for (from, to) in [
        ("authorization_code", "client_credentials"),
        ("code=", "code=x"),
        ("/back", "/other"),
        ("invented", "another"),
    ] {
        let body = form(&mut provider, now).replacen(from, to, 1);
        let answer = provider.answer(&ask("POST", "token", "", &body), now);
        assert_eq!((answer.status, &answer.body), ("400 Bad Request", &refused));
    }
    let body = form(&mut provider, now);
    let request = ask("POST", "token", "", &body);
    let answer = provider.answer(&request, now + LIFE);
    assert_eq!(answer.status, "200 OK");
    assert_eq!(provider.answer(&request, now + LIFE).body, refused);

    let body = form(&mut provider, now);
    let late = now + LIFE + std::time::Duration::from_millis(1);
    let answer = provider.answer(&ask("POST", "token", "", &body), late);
    assert_eq!(answer.body, refused);
    assert!(provider.logins.is_empty());
}

#[test]
fn only_the_test_client_is_taken() {
    let mut provider = provider("");
    let body = form(&mut provider, Instant::now());
    for authorization in ["", "Basic", "Basic cmVhbDpyZWFs"] {
        let request = Request {
            authorization: authorization.to_owned(),
            ..ask("POST", "token", "", &body)
        };
        let answer = provider.answer(&request, Instant::now());
        assert_eq!(answer.status, "401 Unauthorized");
        assert_eq!(answer.body, json!({ "error": "invalid_client" }));
    }
}

#[test]
fn each_fault_changes_one_thing_of_the_token() {
    let token = |fault: &str| {
        let mut provider = provider(fault);
        let now = Instant::now();
        let body = form(&mut provider, now);
        let answer = provider.answer(&ask("POST", "token", "", &body), now);
        answer.body["id_token"].as_str().expect("text").to_owned()
    };
    let good = token("");
    assert_eq!(part(&good, 0), json!({ "alg": "RS256", "kid": "rsa1" }));
    let claims = part(&good, 1);
    let exp = claims["exp"].as_u64().expect("a number");
    assert_eq!(claims["iat"].as_u64().map(|iat| iat + 60), Some(exp));
    assert_eq!(claims["email_verified"], json!("true"));
    assert_eq!(claims["nonce"], json!("n"));
    assert_eq!(claims.get("azp"), None);

    for fault in FAULTS {
        let bad = token(fault);
        let (header, claims) = (part(&bad, 0), part(&bad, 1));
        let has = match fault {
            "wrong-nonce" => claims["nonce"] == "outro-nonce",
            "wrong-audience" => claims["aud"] == "outro-cliente.invalid",
            "wrong-issuer" => claims["iss"] == "https://emissor-errado.invalid/",
            "expired" => claims["exp"].as_u64() < Some(exp),
            "alg-none" => header["alg"] == "none" && bad.ends_with('.'),
            "hs256" => header["alg"] == "HS256",
            "unknown-kid" => header["kid"] == "rsa2",
            _ => header["alg"] == "RS256",
        };
        assert!(has, "{fault}");
    }
}

#[test]
fn the_public_key_is_written_as_pem() {
    let pem = provider("").public_pem();
    let lines: Vec<_> = pem.lines().collect();
    assert_eq!(lines.first(), Some(&"-----BEGIN PUBLIC KEY-----"));
    assert_eq!(lines.last(), Some(&"-----END PUBLIC KEY-----"));
    let der = STANDARD.decode(lines[1..lines.len() - 1].concat());
    assert_eq!(der.expect("base64").len(), 294);
    assert!(lines.iter().all(|line| line.len() <= 64));
}

#[test]
fn the_configuration_names_the_addresses_and_the_rest_is_not_found() {
    let mut provider = provider("");
    let now = Instant::now();
    let path = ".well-known/openid-configuration";
    let answer = provider.answer(&ask("GET", path, "", ""), now);
    assert_eq!(answer.body["issuer"], json!("http://127.0.0.1:8080/"));
    let keys = "http://127.0.0.1:8080/jwk";
    assert_eq!(answer.body["jwks_uri"], json!(keys));
    let answer = provider.answer(&ask("GET", "jwk", "", ""), now);
    assert_eq!(answer.body["keys"][0]["kid"], json!("rsa1"));
    for (method, path) in [("GET", ""), ("POST", "authorize"), ("GET", "token")] {
        let answer = provider.answer(&ask(method, path, "", ""), now);
        assert_eq!(answer.status, "404 Not Found");
    }
}
