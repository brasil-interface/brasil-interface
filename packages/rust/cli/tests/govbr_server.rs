//! `brasili govbr-server`, the real program, used by the real client of the library.

use brasil_interface_apis::govbr::{
    AuthorizationRequest, ExchangeRequest, authorization_url, exchange_code,
};
use brasil_interface_apis::{ApiError, ApiErrorKind};
use brasili::govbr_server;
use std::error::Error;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::Duration;

type Outcome<T = ()> = Result<T, Box<dyn Error>>;

const VERIFIER: &str = "invented-verifier-0123456789-0123456789-abcdef";
const BACK: &str = "http://localhost:3000/back";

/// A running program, and the three lines it printed. It stops when the test ends.
struct Server {
    program: Child,
    issuer: String,
    client: String,
    word: String,
}

impl Drop for Server {
    fn drop(&mut self) {
        _ = self.program.kill();
        _ = self.program.wait();
    }
}

impl Server {
    fn start(options: &[&str]) -> Outcome<Self> {
        let mut program = Command::new(env!("CARGO_BIN_EXE_brasili"))
            .args(["govbr-server", "--port", "0"])
            .args(options)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()?;
        let mut lines = BufReader::new(program.stdout.take().ok_or("no stdout")?).lines();
        let mut line = || lines.next().ok_or("no line");
        Ok(Self {
            issuer: line()??,
            client: line()??,
            word: line()??,
            program,
        })
    }

    /// Logs in as a browser does, and gives the request of the program for the code that came back.
    fn login(&self) -> Outcome<ExchangeRequest> {
        login(&self.issuer, &self.client, &self.word)
    }

    /// Everything the program wrote to stderr, once it stops.
    fn stop(mut self) -> Outcome<String> {
        self.program.kill()?;
        let mut text = String::new();
        let mut errors = self.program.stderr.take().ok_or("no stderr")?;
        errors.read_to_string(&mut text)?;
        Ok(text)
    }
}

fn login(issuer: &str, client: &str, word: &str) -> Outcome<ExchangeRequest> {
    let url = authorization_url(&AuthorizationRequest {
        client_id: client.to_owned(),
        redirect_uri: BACK.to_owned(),
        state: "state 1+&".to_owned(),
        nonce: "nonce-1".to_owned(),
        code_verifier: VERIFIER.to_owned(),
        issuer: Some(issuer.to_owned()),
        ..AuthorizationRequest::default()
    })?;
    let browser: ureq::Agent = ureq::Agent::config_builder()
        .max_redirects(0)
        .build()
        .into();
    let answer = browser.get(url).call()?;
    assert_eq!(answer.status(), 302);
    assert_eq!(answer.headers()["x-simulador"], "brasil-interface");
    let place = answer.headers()["location"].to_str()?;
    let code = place.strip_prefix("http://localhost:3000/back?code=");
    let code = code.and_then(|rest| rest.strip_suffix("&state=state%201%2B%26"));
    Ok(ExchangeRequest {
        client_id: client.to_owned(),
        client_secret: word.to_owned(),
        redirect_uri: BACK.to_owned(),
        code: code.ok_or("no code")?.to_owned(),
        state: "state 1+&".to_owned(),
        expected_state: "state 1+&".to_owned(),
        expected_nonce: "nonce-1".to_owned(),
        code_verifier: VERIFIER.to_owned(),
        issuer: Some(issuer.to_owned()),
    })
}

fn kind<T>(outcome: Result<T, ApiError>) -> Option<(ApiErrorKind, &'static str)> {
    outcome.err().map(|error| (error.kind, error.rule))
}

/// The answer to a raw GET.
fn raw(address: &str, headers: &str) -> Outcome<String> {
    let mut stream = TcpStream::connect(address)?;
    stream.set_read_timeout(Some(Duration::from_secs(5)))?;
    write!(stream, "GET /jwk HTTP/1.1\r\n{headers}\r\n")?;
    let mut text = String::new();
    stream.read_to_string(&mut text)?;
    Ok(text)
}

fn address(issuer: &str) -> &str {
    issuer.trim_start_matches("http://").trim_end_matches('/')
}

#[test]
fn the_invented_person_logs_in_and_nothing_received_is_printed() -> Outcome {
    let server = Server::start(&[])?;
    assert_eq!(server.client, "cliente-de-teste.invalid");
    let request = server.login()?;
    let session = exchange_code(&request)?;
    assert_eq!(session.sub, "00000000191");
    assert_eq!(session.issuer, server.issuer);
    assert_eq!(session.name.as_deref(), Some("Pessoa de Teste"));
    assert_eq!(
        session.email.as_deref(),
        Some("pessoa.de.teste@example.com")
    );
    assert_eq!(session.email_verified, Some(true));
    assert_eq!(session.amr, Some(vec!["passwd".to_owned()]));
    assert_eq!(session.level.as_deref(), Some("gold"));

    // The code is spent.
    let refused = Some((ApiErrorKind::InvalidInput, "govbr.R5"));
    assert_eq!(kind(exchange_code(&request)), refused);
    let errors = server.stop()?;
    assert!(
        errors.starts_with("SIMULATOR ") && errors.lines().count() == 1,
        "{errors}"
    );
    Ok(())
}

#[test]
fn each_fault_is_refused_by_the_client() -> Outcome {
    for fault in [
        "wrong-nonce",
        "wrong-audience",
        "wrong-issuer",
        "expired",
        "alg-none",
        "hs256",
        "unknown-kid",
        "changed-signature",
    ] {
        let server = Server::start(&["--fault", fault])?;
        let got = kind(exchange_code(&server.login()?));
        assert_eq!(got, Some((ApiErrorKind::Upstream, "govbr.R6")), "{fault}");
    }
    Ok(())
}

#[test]
fn another_client_or_verifier_is_refused() -> Outcome {
    let server = Server::start(&[])?;
    let request = ExchangeRequest {
        client_secret: "another".to_owned(),
        ..server.login()?
    };
    let refused = Some((ApiErrorKind::Auth, "govbr.R5"));
    assert_eq!(kind(exchange_code(&request)), refused);
    let request = ExchangeRequest {
        client_id: "another".to_owned(),
        ..server.login()?
    };
    assert_eq!(kind(exchange_code(&request)), refused);
    let request = ExchangeRequest {
        code_verifier: "a".repeat(43),
        ..server.login()?
    };
    let refused = Some((ApiErrorKind::InvalidInput, "govbr.R5"));
    assert_eq!(kind(exchange_code(&request)), refused);
    Ok(())
}

#[test]
fn another_host_and_a_web_page_are_refused() -> Outcome {
    let server = Server::start(&[])?;
    let address = address(&server.issuer);
    let good = raw(address, &format!("Host: {address}\r\n"))?;
    assert!(good.starts_with("HTTP/1.1 200 OK\r\n"), "{good}");
    for headers in [
        "Host: example.com\r\n".to_owned(),
        format!("Host: {address}\r\nOrigin: https://example.com\r\n"),
        format!("Host: {address}\r\nOrigin: http://{address}\r\n"),
    ] {
        let answer = raw(address, &headers)?;
        assert!(
            answer.starts_with("HTTP/1.1 400 Bad Request\r\n"),
            "{answer}"
        );
        assert!(answer.contains("X-Simulador: brasil-interface\r\n"));
    }
    Ok(())
}

/// The same server inside the test, where the coverage run can see it.
#[test]
fn the_command_runs_inside_a_program() -> Outcome {
    for port in 21_000_u16..21_100 {
        let words = ["govbr-server".to_owned(), format!("--port={port}")];
        let matches = govbr_server::command().try_get_matches_from(words)?;
        let running = thread::spawn(move || govbr_server::run(&matches));
        let address = format!("127.0.0.1:{port}");
        // It ends only when the port is taken.
        while !running.is_finished() {
            let answer = raw(&address, "Host: example.com\r\n");
            if answer.is_ok_and(|text| text.contains("X-Simulador")) {
                let issuer = format!("http://{address}/");
                let word = "segredo-de-teste-sem-valor";
                let request = login(&issuer, "cliente-de-teste.invalid", word)?;
                assert_eq!(exchange_code(&request)?.sub, "00000000191");
                return Ok(());
            }
            thread::sleep(Duration::from_millis(5));
        }
    }
    Err("no free port".into())
}

#[test]
fn a_port_in_use_or_an_unknown_fault_ends_the_command() -> Outcome {
    let busy = TcpListener::bind("127.0.0.1:0")?;
    let port = busy.local_addr()?.port().to_string();
    for (options, code, message) in [
        (["--port", &port], 1, "cannot listen on port"),
        (["--fault", "none"], 2, "invalid value"),
    ] {
        let out = Command::new(env!("CARGO_BIN_EXE_brasili"))
            .arg("govbr-server")
            .args(options)
            .output()?;
        assert_eq!((out.status.code(), out.stdout.len()), (Some(code), 0));
        assert!(String::from_utf8(out.stderr)?.contains(message));
    }
    Ok(())
}
