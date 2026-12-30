//! A running simulator, a server that takes its notices, and the bodies the tests send.

use brasili::pix_server;
use serde_json::{Value, json};
use std::error::Error;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicU16, Ordering};
use std::thread;
use std::time::Duration;

pub type Outcome<T = ()> = Result<T, Box<dyn Error>>;

pub const TXID: &str = "simuladorTeste00000000000001";
pub const FAR: &str = "2999-01-10";

/// The next port to try. Each test takes its own, below the range the system picks from. To let the
/// system pick one and free it is not safe: another test can get it before the server starts.
static NEXT: AtomicU16 = AtomicU16::new(20_000);

/// A server on a free port, ready to answer. It stops with the test process.
pub struct Server {
    port: u16,
}

impl Server {
    pub fn start() -> Outcome<Self> {
        loop {
            let port = NEXT.fetch_add(1, Ordering::Relaxed);
            let words = ["pix-server".to_owned(), format!("--port={port}")];
            let matches = pix_server::command().try_get_matches_from(words)?;
            let running = thread::spawn(move || pix_server::run(&matches));
            let server = Self { port };
            // It ends only when the port is taken.
            while !running.is_finished() {
                let answer = server.send("GET", "/", "");
                if answer.is_ok_and(|(head, _)| head.contains("X-Simulador")) {
                    return Ok(server);
                }
                thread::sleep(Duration::from_millis(5));
            }
        }
    }

    /// The head of the answer, and its body as JSON or null.
    pub fn send(&self, method: &str, path: &str, body: &str) -> Outcome<(String, Value)> {
        self.send_from("127.0.0.1", method, path, body)
    }

    /// The same, for a request that names another host.
    pub fn send_from(
        &self,
        host: &str,
        method: &str,
        path: &str,
        body: &str,
    ) -> Outcome<(String, Value)> {
        let mut stream = TcpStream::connect(("127.0.0.1", self.port))?;
        stream.set_read_timeout(Some(Duration::from_secs(2)))?;
        let length = body.len();
        write!(
            stream,
            "{method} {path} HTTP/1.1\r\nHost: {host}\r\nContent-Length: {length}\r\n\r\n{body}"
        )?;
        let mut text = String::new();
        stream.read_to_string(&mut text)?;
        let (head, body) = text.split_once("\r\n\r\n").ok_or("no head")?;
        let body = if body.is_empty() { "null" } else { body };
        Ok((head.to_owned(), serde_json::from_str(body)?))
    }

    /// The status and the body of the answer.
    pub fn ask(&self, method: &str, path: &str, body: &Value) -> Outcome<(u16, Value)> {
        let (head, answer) = self.send(method, path, &body.to_string())?;
        let status = head.split(' ').nth(1).ok_or("no status")?.parse()?;
        Ok((status, answer))
    }

    pub fn ok(&self, method: &str, path: &str, body: &Value) -> Outcome<Value> {
        let (status, answer) = self.ask(method, path, body)?;
        assert!(status < 300, "{method} {path}: {answer}");
        Ok(answer)
    }

    /// Asserts a refusal: its status, its error type and the property at fault.
    pub fn refuses(&self, request: (&str, &str, &Value), wanted: (u16, &str, &str)) -> Outcome {
        let (method, path, body) = request;
        let (status, answer) = self.ask(method, path, body)?;
        let kind = text(&answer, "/type")
            .rsplit('/')
            .next()
            .unwrap_or_default()
            .to_owned();
        let property = text(&answer, "/violacoes/0/propriedade");
        assert_eq!(
            (status, kind.as_str(), property),
            wanted,
            "{method} {path} {body}"
        );
        assert_eq!(answer.pointer("/status"), Some(&json!(status)));
        Ok(())
    }
}

/// A server of the program under test, that takes notices.
pub struct Hook(pub TcpListener);

impl Hook {
    pub fn start() -> Outcome<(Self, String)> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let url = format!("http://localhost:{}/avisos/", listener.local_addr()?.port());
        Ok((Self(listener), url))
    }

    /// The path and the body of the next notice.
    pub fn next(&self) -> Outcome<(String, Value)> {
        let (mut stream, _) = self.0.accept()?;
        let (mut bytes, mut part) = (Vec::new(), [0; 4096]);
        loop {
            let read = stream.read(&mut part)?;
            bytes.extend_from_slice(part.get(..read).unwrap_or_default());
            let text = String::from_utf8(bytes.clone())?;
            let whole = text.split_once("\r\n\r\n");
            if let Some((head, Ok(body))) = whole.map(|(h, b)| (h, serde_json::from_str(b))) {
                stream.write_all(b"HTTP/1.1 200 OK\r\n\r\n")?;
                let path = head.split(' ').nth(1).ok_or("no path")?;
                return Ok((path.to_owned(), body));
            }
        }
    }
}

pub fn text<'a>(value: &'a Value, path: &str) -> &'a str {
    value
        .pointer(path)
        .and_then(Value::as_str)
        .unwrap_or_default()
}

pub fn charge() -> Value {
    json!({
        "calendario": { "expiracao": 3600 },
        "devedor": { "cnpj": "11222333000181", "nome": "Empresa de Teste" },
        "valor": { "original": "37.00" },
        "chave": "cobranca@example.com",
        "infoAdicionais": [{ "nome": "Pedido", "valor": "123" }],
    })
}

pub fn due() -> Value {
    json!({
        "calendario": { "dataDeVencimento": FAR },
        "devedor": { "cpf": "12345678909", "nome": "Fulano de Teste" },
        "valor": {
            "original": "100.00",
            "multa": { "modalidade": 2, "valorPerc": "2.00" },
            "desconto": { "modalidade": 1, "descontoDataFixa": [{ "data": "2999-01-05", "valorPerc": "5.00" }] },
        },
        "chave": "cobranca@example.com",
    })
}

pub fn recurrence(policy: &str) -> Value {
    json!({
        "vinculo": { "contrato": "123", "devedor": { "cpf": "12345678909", "nome": "Fulano de Teste" } },
        "calendario": { "dataInicial": FAR, "periodicidade": "MENSAL" },
        "politicaRetentativa": policy,
    })
}

pub fn recurring(id: &str, date: &str) -> Value {
    json!({
        "idRec": id,
        "calendario": { "dataDeVencimento": date },
        "valor": { "original": "35.00" },
        "ajusteDiaUtil": false,
        "recebedor": { "conta": "123", "tipoConta": "CORRENTE" },
    })
}

pub fn confirmation(id: &str) -> Value {
    json!({
        "idRec": id,
        "calendario": { "dataExpiracaoSolicitacao": "2999-01-01T00:00:00Z" },
        "destinatario": { "conta": "1", "cpf": "12345678909", "ispbParticipante": "12345678" },
    })
}
