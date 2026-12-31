//! An invented tax authority on this computer. It takes only certificates of the invented company root.

use std::collections::HashMap;
use std::io::{BufRead as _, BufReader, Read as _, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

use rustls::crypto::aws_lc_rs::default_provider;
use rustls::pki_types::{PrivateKeyDer, PrivatePkcs8KeyDer};
use rustls::server::WebPkiClientVerifier;
use rustls::{RootCertStore, ServerConfig, ServerConnection, StreamOwned};

use super::certificates::{INVENTED, Issued};

/// A request that came. The names of the headers are in small letters.
#[derive(Debug, Clone)]
pub struct Seen {
    pub start: String,
    pub headers: HashMap<String, String>,
    pub body: String,
    pub client: Vec<u8>,
}

/// What the server does to the connection after a request. Then it closes it.
type Answer = Box<dyn Fn(&mut dyn Write) + Send + Sync>;

pub struct Fake {
    address: SocketAddr,
    seen: Arc<Mutex<Vec<Seen>>>,
    stopped: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
}

impl Fake {
    pub fn new(answer: impl Fn(&mut dyn Write) + Send + Sync + 'static) -> Self {
        Self::with(&INVENTED.server, answer)
    }

    /// A server with this certificate.
    pub fn with(own: &Issued, answer: impl Fn(&mut dyn Write) + Send + Sync + 'static) -> Self {
        let provider = Arc::new(default_provider());
        let mut roots = RootCertStore::empty();
        roots.add(INVENTED.root.der.clone().into()).unwrap();
        let clients =
            WebPkiClientVerifier::builder_with_provider(Arc::new(roots), provider.clone());
        let key = PrivateKeyDer::from(PrivatePkcs8KeyDer::from(own.key.pkcs8.clone()));
        let config = ServerConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_client_cert_verifier(clients.build().unwrap())
            .with_single_cert(vec![own.der.clone().into()], key)
            .unwrap();
        let config = Arc::new(config);
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let seen = Arc::new(Mutex::new(Vec::new()));
        let stopped = Arc::new(AtomicBool::new(false));
        let answer: Answer = Box::new(answer);
        let thread = thread::spawn({
            let (seen, stopped) = (Arc::clone(&seen), Arc::clone(&stopped));
            move || {
                for stream in listener.incoming() {
                    if stopped.load(Ordering::SeqCst) {
                        return;
                    }
                    let connection = ServerConnection::new(Arc::clone(&config)).unwrap();
                    serve(connection, stream.unwrap(), &seen, &answer);
                }
            }
        });
        Self {
            address,
            seen,
            stopped,
            thread: Some(thread),
        }
    }

    pub fn url(&self) -> String {
        format!("https://{}/", self.address)
    }

    pub fn seen(&self) -> Vec<Seen> {
        self.seen.lock().unwrap().clone()
    }

    /// Waits for the last answer to end.
    pub fn stop(&mut self) {
        self.stopped.store(true, Ordering::SeqCst);
        if let Some(thread) = self.thread.take() {
            drop(TcpStream::connect(self.address));
            thread.join().unwrap();
        }
    }
}

impl Drop for Fake {
    fn drop(&mut self) {
        self.stop();
    }
}

/// One connection. A client that goes away is no error here: the test sees what it did.
fn serve(
    connection: ServerConnection,
    stream: TcpStream,
    seen: &Mutex<Vec<Seen>>,
    answer: &Answer,
) {
    let mut reader = BufReader::new(StreamOwned::new(connection, stream));
    let mut lines = Vec::new();
    loop {
        let mut line = String::new();
        match reader.read_line(&mut line) {
            Err(_) | Ok(0) => return,
            Ok(_) if line == "\r\n" => break,
            Ok(_) => lines.push(line.trim_end().to_owned()),
        }
    }
    let headers: HashMap<_, _> = lines[1..]
        .iter()
        .map(|line| {
            let (name, value) = line.split_once(": ").unwrap();
            (name.to_ascii_lowercase(), value.to_owned())
        })
        .collect();
    let mut body = vec![0; headers["content-length"].parse().unwrap()];
    reader.read_exact(&mut body).unwrap();
    let mut stream = reader.into_inner();
    seen.lock().unwrap().push(Seen {
        start: lines[0].clone(),
        headers,
        body: String::from_utf8(body).unwrap(),
        client: stream.conn.peer_certificates().unwrap()[0].to_vec(),
    });
    answer(&mut stream);
    stream.conn.send_close_notify();
    let _ = stream.flush();
}

/// A whole HTTP reply.
pub fn reply(status: u64, headers: &[(&str, &str)], body: &str) -> String {
    let more = headers.iter().fold(String::new(), |all, (name, value)| {
        all + name + ": " + value + "\r\n"
    });
    let size = body.len();
    format!("HTTP/1.1 {status} Invented\r\n{more}content-length: {size}\r\n\r\n{body}")
}

/// Answers with a text.
pub fn saying(text: String) -> impl Fn(&mut dyn Write) + Send + Sync {
    move |stream| {
        let _ = stream.write_all(text.as_bytes());
    }
}
