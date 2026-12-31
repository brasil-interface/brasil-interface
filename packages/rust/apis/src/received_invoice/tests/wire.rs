//! The wire and the TLS, against a server on this computer.

use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread::sleep;
use std::time::{Duration, Instant};

use serde_json::{Value, json};

use super::certificates::{INVENTED, Issued, Key};
use super::empty;
use super::server::{Fake, saying};
use super::support::{CASES, compared, options_for, ruled, run};
use crate::received_invoice::ReceivedInvoiceOptions;
use crate::{ApiError, ClientOptions};

const TRANSPORT: &str = "C-ERR-2";
const BLOCK: usize = 1 << 20;

fn list(server: &Fake) -> Result<Value, ApiError> {
    run("listSince", &json!({}), options_for(server, &Value::Null))
}

fn fails(server: &Fake, kind: &str) {
    compared(&list(server).unwrap_err(), &ruled(kind, TRANSPORT, None)).unwrap();
}

/// A server of another root or host gets no request (`receivedInvoice.R1`).
#[test]
fn the_certificate_of_the_server_is_checked() {
    let other = Issued::new("Another CA", Key::new(), None);
    for own in [
        Issued::new("127.0.0.1", Key::new(), Some(&other)),
        Issued::new("127.0.0.2", Key::new(), Some(&INVENTED.server_root)),
    ] {
        let server = Fake::with(&own, saying(empty()));
        fails(&server, "network");
        assert!(server.seen().is_empty());
    }
}

/// Nothing is retried (`receivedInvoice.R4`), and no part of the reply is in the error (`receivedInvoice.R10`).
#[test]
fn a_broken_reply_is_one_request() {
    let body = CASES["texts"]["empty"].as_str().unwrap();
    let short = format!("HTTP/1.1 200 OK\r\ncontent-length: 99999\r\n\r\n{body}");
    let mut not_utf8 = format!("HTTP/1.1 200 OK\r\nconnection: close\r\n\r\n{body}").into_bytes();
    not_utf8.push(0xff);
    for (kind, bytes) in [
        ("network", Vec::new()),
        ("network", short.into_bytes()),
        ("upstream", not_utf8),
    ] {
        let server = Fake::new(move |stream| {
            let _ = stream.write_all(&bytes);
        });
        fails(&server, kind);
        assert_eq!(server.seen().len(), 1);
    }
}

/// A reply with no end is read up to 16 MiB, not to its end or the time limit (`receivedInvoice.R4`).
#[test]
fn reading_stops_at_the_limit() {
    let sent = Arc::new(AtomicUsize::new(0));
    let count = Arc::clone(&sent);
    let mut server = Fake::new(move |stream| {
        let _ = stream.write_all(b"HTTP/1.1 200 OK\r\nconnection: close\r\n\r\n");
        while count.load(Ordering::SeqCst) < 64 * BLOCK
            && stream.write_all(&vec![b' '; BLOCK]).is_ok()
        {
            count.fetch_add(BLOCK, Ordering::SeqCst);
        }
    });
    fails(&server, "upstream");
    server.stop();
    // What the sockets hold comes on top of the 16.
    assert!(sent.load(Ordering::SeqCst) < 32 * BLOCK, "{sent:?}");
}

/// A server that says nothing, or a byte now and then, is a timeout, with one request (`receivedInvoice.R4`).
#[test]
fn the_time_limit_is_for_the_whole_reply() {
    for first in ["", "HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\n"] {
        let server = Fake::new(move |stream| {
            let _ = stream.write_all(first.as_bytes());
            for _ in 0..60 {
                sleep(Duration::from_millis(50));
                let _ = stream.write_all(if first.is_empty() { b"" } else { b" " });
            }
        });
        let options = ReceivedInvoiceOptions {
            timeout: Some(Duration::from_millis(500)),
            ..options_for(&server, &Value::Null)
        };
        let began = Instant::now();
        let error = run("listSince", &json!({}), options).unwrap_err();
        let took = began.elapsed();
        compared(&error, &ruled("timeout", TRANSPORT, None)).unwrap();
        assert!(took < Duration::from_secs(2), "{took:?}");
        assert_eq!(server.seen().len(), 1);
    }
}

#[test]
fn the_client_options_are_used() {
    let server = Fake::new(saying(empty()));
    let options = ReceivedInvoiceOptions {
        server_ca_pem: Some(INVENTED.server_root.pem()),
        ..ReceivedInvoiceOptions::from(ClientOptions {
            base_url: Some(server.url()),
            user_agent: Some("invented".to_owned()),
            ..ClientOptions::default()
        })
    };
    run("listSince", &json!({}), options).unwrap();
    let headers = &server.seen()[0].headers;
    assert_eq!(headers["user-agent"], "invented");
    assert_eq!(headers["accept"], "text/xml");
}
