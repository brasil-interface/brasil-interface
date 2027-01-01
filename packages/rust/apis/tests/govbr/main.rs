//! The gov.br login client against a server on this computer. Every person, client and code here is
//! invented, and the keys are new in each run.

#[cfg(test)]
mod support;

use std::net::TcpListener;
use std::time::Duration;

use aws_lc_rs::encoding::{AsDer, PublicKeyX509Der};
use aws_lc_rs::signature::{KeyPair as _, RSA_PKCS1_SHA256, RSA_PKCS1_SHA512};
use aws_lc_rs::{digest, hmac};
use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use brasil_interface_apis::govbr::{
    AuthorizationRequest, ExchangeRequest, GovbrSession, STAGING_ISSUER, authorization_url,
    exchange_code, exchange_code_with,
};
use brasil_interface_apis::{ApiErrorKind, ClientOptions};
use jsonwebtoken::get_current_timestamp as now;
use serde_json::{Value, json};
use support::{
    CLIENT, ID_CLAIM, KEY, OTHER, R5, R6, SECRETS, Server, TestResult, VERIFIER, b64, failure,
    input, jwk, login, signed, signed_by, with,
};

#[test]
fn the_address_has_the_challenge_and_not_the_verifier() -> TestResult {
    let challenge = b64(digest::digest(&digest::SHA256, VERIFIER.as_bytes()));
    assert_eq!(
        authorization_url(&login())?,
        format!(
            "https://sso.acesso.gov.br/authorize?response_type=code&client_id=test-client.example\
             &scope=openid%20email%20profile%20govbr_confiabilidades%20govbr_confiabilidades_idtoken\
             &redirect_uri=https%3A%2F%2Fapp.example%2Fback%3Fa%3D1%26b%3D2&nonce=nonce-1&state=state-1\
             &code_challenge={challenge}&code_challenge_method=S256"
        )
    );
    // RFC 7636, appendix B.
    let url = authorization_url(&AuthorizationRequest {
        code_verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk".into(),
        ..login()
    })?;
    assert!(url.contains("code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&"));
    Ok(())
}

#[test]
fn an_issuer_is_one_of_three() -> TestResult {
    let at = |issuer: &str| {
        authorization_url(&AuthorizationRequest {
            issuer: Some(issuer.into()),
            ..login()
        })
    };
    for issuer in [STAGING_ISSUER, "http://127.0.0.1:8080/"] {
        let start = format!("{issuer}authorize?");
        assert!(at(issuer)?.starts_with(&start));
        assert!(at(issuer.trim_end_matches('/'))?.starts_with(&start));
    }
    for issuer in [
        "",
        "http://sso.acesso.gov.br/",
        "https://sso.acesso.gov.br//",
        "https://sso.acesso.gov.br.evil.example/",
        "https://user@sso.acesso.gov.br/",
        "http://localhost:8080/",
        "http://127.0.0.1/",
        "http://127.0.0.1:0/",
        "http://127.0.0.1:+80/",
        "http://127.0.0.1:080/",
        "http://127.0.0.1:65536/",
        "http://127.0.0.1:8080@evil.example/",
        "http://127.0.0.1:8080/x/",
        "https://127.0.0.1:8080/",
    ] {
        let wanted = (ApiErrorKind::InvalidArgument, "govbr.R1", Some("issuer"));
        assert_eq!(failure(at(issuer)), wanted, "{issuer}");
    }
    Ok(())
}

#[test]
fn a_login_with_a_bad_value_is_refused() {
    type Change = fn(&mut AuthorizationRequest);
    let cases: [(Change, &str, &str); 8] = [
        (|r| r.client_id = " ".into(), "govbr.R2", "clientId"),
        (|r| r.redirect_uri.clear(), "govbr.R2", "redirectUri"),
        (|r| r.state.clear(), "govbr.R2", "state"),
        (|r| r.nonce.clear(), "govbr.R2", "nonce"),
        (
            |r| r.scope = Some("email openid2".into()),
            "govbr.R2",
            "scope",
        ),
        (
            |r| r.code_verifier = "a".repeat(42),
            "govbr.R3",
            "codeVerifier",
        ),
        (
            |r| r.code_verifier = "a".repeat(129),
            "govbr.R3",
            "codeVerifier",
        ),
        (
            |r| r.code_verifier = "a".repeat(43) + "+",
            "govbr.R3",
            "codeVerifier",
        ),
    ];
    for (change, rule, field) in cases {
        let mut request = login();
        change(&mut request);
        let wanted = (ApiErrorKind::InvalidArgument, rule, Some(field));
        assert_eq!(failure(authorization_url(&request)), wanted);
    }
}

#[test]
fn the_code_is_sent_once_and_who_logged_in_comes_back() -> TestResult {
    let server = Server::start()?;
    let exp = now() + 60;
    server.serve(&signed(&server.claims(&json!({
        "exp": exp, "nbf": now() - 1, "azp": CLIENT, "aud": ["another", CLIENT],
        "name": "Pessoa Inventada", "email": "pessoa@example.com", "email_verified": "true",
        "amr": ["passwd", "captcha"], "reliability_info": { "level": "gold" },
    }))));
    let session = exchange_code(&ExchangeRequest {
        issuer: Some(server.issuer.trim_end_matches('/').into()),
        ..server.request()
    })?;
    assert_eq!(
        session,
        GovbrSession {
            sub: ID_CLAIM.into(),
            issuer: server.issuer.clone(),
            expires_at: exp,
            name: Some("Pessoa Inventada".into()),
            email: Some("pessoa@example.com".into()),
            email_verified: Some(true),
            amr: Some(vec!["passwd".into(), "captcha".into()]),
            level: Some("gold".into()),
        }
    );
    let requests: Vec<_> = server.requests.try_iter().collect();
    let [(token, body), (keys, _)] = &requests[..] else {
        return Err("not two requests".into());
    };
    let credential = STANDARD.encode(format!("{CLIENT}:invented-secret"));
    assert!(token.starts_with("POST /token HTTP/1.1\r\n"));
    assert!(token.contains(&format!("authorization: Basic {credential}\r\n")));
    assert!(token.contains("content-type: application/x-www-form-urlencoded\r\n"));
    assert!(keys.starts_with("GET /jwk HTTP/1.1\r\n") && !keys.contains("authorization"));
    assert_eq!(
        body,
        &format!(
            "grant_type=authorization_code&code=invented-code\
             &redirect_uri=https%3A%2F%2Fapp.example%2Fback&code_verifier={VERIFIER}"
        )
    );
    Ok(())
}

#[test]
fn an_optional_claim_of_another_type_is_none() -> TestResult {
    let server = Server::start()?;
    for (change, verified, level) in [
        (json!({}), None, None),
        (json!({ "email_verified": false }), Some(false), None),
        (json!({ "email_verified": true }), Some(true), None),
        (json!({ "email_verified": "false" }), Some(false), None),
        (json!({ "email_verified": "yes" }), None, None),
        (
            json!({ "email_verified": 1, "name": 1, "amr": [1], "reliability_info": 1 }),
            None,
            None,
        ),
        (
            json!({ "amr": "passwd", "reliability_info": { "level": "silver" } }),
            None,
            Some("silver"),
        ),
    ] {
        server.serve(&signed(&server.claims(&change)));
        let session = server.exchange()?;
        assert_eq!(
            (session.email_verified, session.level.as_deref()),
            (verified, level)
        );
        assert_eq!((session.name, session.amr), (None, None));
    }
    Ok(())
}

#[test]
fn a_bad_argument_stops_before_any_request() -> TestResult {
    type Change = fn(&mut ExchangeRequest);
    let server = Server::start()?;
    let argument = ApiErrorKind::InvalidArgument;
    let cases: [(Change, ApiErrorKind, &str, &str); 10] = [
        (
            |r| r.state = "state-2".into(),
            ApiErrorKind::InvalidInput,
            "govbr.R4",
            "state",
        ),
        (|r| r.client_id.clear(), argument, "govbr.R4", "clientId"),
        (
            |r| r.client_secret.clear(),
            argument,
            "govbr.R4",
            "clientSecret",
        ),
        (
            |r| r.redirect_uri.clear(),
            argument,
            "govbr.R4",
            "redirectUri",
        ),
        (|r| r.code.clear(), argument, "govbr.R4", "code"),
        (|r| r.state.clear(), argument, "govbr.R4", "state"),
        (
            |r| r.expected_state.clear(),
            argument,
            "govbr.R4",
            "expectedState",
        ),
        (
            |r| r.expected_nonce.clear(),
            argument,
            "govbr.R4",
            "expectedNonce",
        ),
        (
            |r| r.code_verifier.clear(),
            argument,
            "govbr.R3",
            "codeVerifier",
        ),
        (
            |r| r.issuer = Some("https://evil.example/".into()),
            argument,
            "govbr.R1",
            "issuer",
        ),
    ];
    for (change, kind, rule, field) in cases {
        let mut request = server.request();
        change(&mut request);
        assert_eq!(failure(exchange_code(&request)), (kind, rule, Some(field)));
    }
    let options = ClientOptions {
        base_url: Some("https://evil.example".into()),
        ..ClientOptions::default()
    };
    let got = failure(exchange_code_with(&server.request(), options));
    assert_eq!(got, (argument, "govbr.R1", Some("baseUrl")));
    let options = ClientOptions {
        timeout: Some(Duration::ZERO),
        ..ClientOptions::default()
    };
    let got = failure(exchange_code_with(&server.request(), options));
    assert_eq!(got, (argument, "C-NET-2", Some("timeout")));
    assert_eq!(server.count(), 0);
    Ok(())
}

#[test]
fn a_token_with_wrong_claims_is_refused() -> TestResult {
    let server = Server::start()?;
    let slashless = server.issuer.trim_end_matches('/');
    for change in [
        json!({ "nonce": "nonce-2" }),
        json!({ "nonce": null }),
        json!({ "aud": "another" }),
        json!({ "aud": ["another"] }),
        json!({ "aud": null }),
        json!({ "azp": "another" }),
        json!({ "azp": 1 }),
        json!({ "iss": "https://evil.example/" }),
        json!({ "iss": slashless }),
        json!({ "iss": [server.issuer] }),
        json!({ "iss": null }),
        json!({ "exp": now() - 1 }),
        json!({ "exp": now() }),
        json!({ "exp": null }),
        json!({ "exp": "2999" }),
        json!({ "nbf": now() + 60 }),
        json!({ "nbf": "x" }),
        json!({ "sub": null }),
        json!({ "sub": " " }),
        json!({ "sub": 191 }),
    ] {
        server.serve(&signed(&server.claims(&change)));
        assert_eq!(failure(server.exchange()), R6, "{change}");
    }
    Ok(())
}

#[test]
fn a_token_with_a_wrong_header_or_signature_is_refused() -> TestResult {
    let server = Server::start()?;
    let claims = server.claims(&json!({}));
    let rs256 = |key, header: Value| signed_by(key, &RSA_PKCS1_SHA256, &header, &claims);
    let with_secret = |secret: &[u8]| {
        let input = input(&json!({ "alg": "HS256" }), &claims);
        let key = hmac::Key::new(hmac::HMAC_SHA256, secret);
        format!("{input}.{}", b64(hmac::sign(&key, input.as_bytes())))
    };
    let der: PublicKeyX509Der<'_> = KEY.public_key().as_der()?;
    let good = signed(&claims);
    let (head, signature) = (good.split('.').next(), good.rsplit('.').next());
    let other_claims = b64(server.claims(&json!({ "sub": "00000000272" })).to_string());
    let changed = [head, Some(&other_claims), signature].map(Option::unwrap_or_default);
    for (name, token) in [
        ("alg none", input(&json!({ "alg": "none" }), &claims) + "."),
        ("HS256 with the public key", with_secret(der.as_ref())),
        (
            "RS512",
            signed_by(&KEY, &RSA_PKCS1_SHA512, &json!({ "alg": "RS512" }), &claims),
        ),
        ("unknown kid", rs256(&KEY, json!({ "kid": "rsa2" }))),
        ("an unknown crit", rs256(&KEY, json!({ "crit": ["exp"] }))),
        ("no kid", rs256(&KEY, json!({ "kid": null }))),
        ("kid that is not text", rs256(&KEY, json!({ "kid": 1 }))),
        ("another key", rs256(&OTHER, json!({}))),
        (
            "a key inside the token",
            rs256(&OTHER, json!({ "jwk": jwk(&OTHER) })),
        ),
        ("changed claims", changed.join(".")),
        ("not a token", "x".to_owned()),
    ] {
        server.serve(&token);
        assert_eq!(failure(server.exchange()), R6, "{name}");
    }
    Ok(())
}

#[test]
fn a_key_list_that_does_not_fit_is_refused() -> TestResult {
    let server = Server::start()?;
    let modulus = KEY.public_key().modulus();
    // The last 1,024 bits: odd, as a modulus must be.
    let short = &modulus.big_endian_without_leading_zero()[128..];
    for keys in [
        json!({ "keys": [with(jwk(&KEY), &json!({ "n": b64(short) }))] }),
        json!({ "keys": [with(jwk(&KEY), &json!({ "n": "*" }))] }),
        json!({ "keys": [with(jwk(&KEY), &json!({ "use": "enc" }))] }),
        json!({ "keys": [with(jwk(&KEY), &json!({ "alg": "RS384" }))] }),
        json!({ "keys": [with(jwk(&KEY), &json!({ "alg": "RSA-OAEP" }))] }),
        json!({ "keys": [jwk(&KEY), jwk(&KEY)] }),
        json!({ "keys": [] }),
        json!({ "keys": "none" }),
        json!({}),
    ] {
        server.jwk_reply(200, &keys.to_string());
        assert_eq!(failure(server.exchange()), R6, "{keys}");
    }
    server.jwk_reply(500, "");
    assert_eq!(failure(server.exchange()), R5);
    Ok(())
}

/// With the exponent 1, the padded hash is its own signature.
#[test]
fn a_key_with_the_exponent_1_is_refused() -> TestResult {
    let server = Server::start()?;
    let text = input(&json!({}), &server.claims(&json!({})));
    let mut padded = vec![0, 1];
    padded.resize(204, 0xff);
    padded.extend(
        b"\x00\x30\x31\x30\x0d\x06\x09\x60\x86\x48\x01\x65\x03\x04\x02\x01\x05\x00\x04\x20",
    );
    padded.extend(digest::digest(&digest::SHA256, text.as_bytes()).as_ref());
    server.serve(&format!("{text}.{}", b64(padded)));
    let keys = json!({ "keys": [with(jwk(&KEY), &json!({ "e": "AQ" }))] });
    server.jwk_reply(200, &keys.to_string());
    assert_eq!(failure(server.exchange()), R6);
    Ok(())
}

#[test]
fn a_key_for_signatures_is_taken_among_others() -> TestResult {
    let server = Server::start()?;
    let to_encrypt = with(jwk(&OTHER), &json!({ "use": "enc" }));
    let bare = with(jwk(&KEY), &json!({ "use": null, "alg": null }));
    let keys = json!({ "keys": [1, to_encrypt, bare] });
    server.jwk_reply(200, &keys.to_string());
    assert_eq!(server.exchange()?.sub, ID_CLAIM);
    Ok(())
}

#[test]
fn a_refusal_of_the_token_address_is_not_tried_again() -> TestResult {
    let server = Server::start()?;
    let away = format!("Location: {}elsewhere\r\n", server.issuer);
    for (status, headers, wanted) in [
        (
            400,
            "",
            (ApiErrorKind::InvalidInput, "govbr.R5", Some("code")),
        ),
        (401, "", (ApiErrorKind::Auth, "govbr.R5", None)),
        (403, "", (ApiErrorKind::Auth, "govbr.R5", None)),
        (404, "", R5),
        (429, "", (ApiErrorKind::RateLimited, "C-ERR-2", None)),
        (503, "", R5),
        (307, away.as_str(), R5),
    ] {
        server.token_reply(status, headers, "");
        assert_eq!(failure(server.exchange()), wanted, "{status}");
        assert_eq!(server.count(), 1, "{status}");
    }
    Ok(())
}

#[test]
fn a_reply_of_the_wrong_shape_is_upstream() -> TestResult {
    let server = Server::start()?;
    let lone = r#"{"id_token":"x","y":"\ud800"}"#; // DEC-801
    let deep = format!(
        r#"{{"id_token":"x","y":{}{}}}"#,
        "[".repeat(100),
        "]".repeat(100)
    ); // DEC-800
    for body in [
        "",
        "null",
        "[]",
        "{}",
        r#"{"id_token":1}"#,
        r#""eyJ""#,
        lone,
        &deep,
    ] {
        server.token_reply(200, "", body);
        assert_eq!(failure(server.exchange()), R5, "{body}");
    }
    server.token_reply(200, "", &" ".repeat(1024 * 1024 + 1));
    let wanted = (ApiErrorKind::Upstream, "C-ERR-2", None);
    assert_eq!(failure(server.exchange()), wanted);
    server.serve(&signed(&server.claims(&json!({}))));
    server.jwk_reply(200, &" ".repeat(1024 * 1024 + 1));
    assert_eq!(failure(server.exchange()), wanted);
    Ok(())
}

#[test]
fn nothing_listening_is_a_network_error() -> TestResult {
    let port = TcpListener::bind("127.0.0.1:0")?.local_addr()?.port();
    let request = ExchangeRequest {
        issuer: Some(format!("http://127.0.0.1:{port}/")),
        ..Server::start()?.request()
    };
    let wanted = (ApiErrorKind::Network, "C-ERR-2", None);
    assert_eq!(failure(exchange_code(&request)), wanted);
    Ok(())
}

#[test]
fn the_printed_forms_hide_the_secrets_and_the_claims() -> TestResult {
    let server = Server::start()?;
    let (request, session) = (server.request(), server.exchange()?);
    let shown = format!("{:?} {request:?} {session:?}", login());
    assert!(
        !SECRETS.iter().any(|secret| shown.contains(secret)),
        "{shown}"
    );
    assert!(shown.contains(CLIENT) && shown.contains(&server.issuer));
    Ok(())
}
