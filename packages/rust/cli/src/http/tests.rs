use super::{Request, local, pairs, read};

use std::io::{Cursor, Read, Result, Write};

/// A client: what it sends, and what it got.
struct Client {
    sent: Cursor<Vec<u8>>,
    got: Vec<u8>,
}

impl Read for Client {
    fn read(&mut self, buffer: &mut [u8]) -> Result<usize> {
        self.sent.read(buffer)
    }
}

impl Write for Client {
    fn write(&mut self, bytes: &[u8]) -> Result<usize> {
        self.got.write(bytes)
    }

    fn flush(&mut self) -> Result<()> {
        self.got.flush()
    }
}

fn ask(sent: impl AsRef<[u8]>) -> (Option<Request>, Vec<u8>) {
    let sent = Cursor::new(sent.as_ref().to_vec());
    let mut client = Client {
        sent,
        got: Vec::new(),
    };
    (read(&mut client), client.got)
}

#[test]
fn a_request_has_its_path_query_and_body_decoded() {
    let (request, got) = ask(
        "PUT /webhook/a%40b.c%zz%4?x=1%2B&y&z=%C3%A9 HTTP/1.1\r\nHost: LocalHost:8080\r\nAccept: */*\r\nAuthorization: Basic eDp5\r\nContent-Length: 2\r\n\r\n{}extra",
    );
    let expected = Request {
        method: "PUT".to_owned(),
        path: vec!["webhook".to_owned(), "a@b.c%zz%4".to_owned()],
        query: "x=1%2B&y&z=%C3%A9".to_owned(),
        authorization: "Basic eDp5".to_owned(),
        body: b"{}".to_vec(),
    };
    let query = [("x", "1+"), ("z", "é")].map(|(name, value)| (name.to_owned(), value.to_owned()));
    assert_eq!(pairs(&expected.query), query);
    assert_eq!((request, got), (Some(expected), Vec::new()));
}

#[test]
fn a_body_in_chunks_is_joined_and_a_client_that_waits_is_told_to_go_on() {
    let (request, got) = ask(
        "POST /cob HTTP/1.1\nTransfer-Encoding: chunked\nExpect: 100-continue\n\n3;a=b\r\nabc\r\nA\r\n0123456789\r\n0\r\n\r\n",
    );
    assert_eq!(
        request.map(|request| request.body),
        Some(b"abc0123456789".to_vec())
    );
    assert_eq!(got, b"HTTP/1.1 100 Continue\r\n\r\n");
}

#[test]
fn bytes_that_are_not_a_whole_request_give_nothing() {
    let long = format!("GET / HTTP/1.1\r\nx: {}\r\n\r\n", "x".repeat(1_048_576));
    let chunked = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n";
    for sent in [
        "",
        "GET / HTTP/1.1",
        "GET\r\n\r\n",
        "GET / HTTP/1.1\r\n",
        "GET / HTTP/1.1\r\nno colon\r\n\r\n",
        "POST / HTTP/1.1\r\nOrigin: https://example.com\r\n\r\n",
        "GET / HTTP/1.1\r\nHost: example.com:8080\r\n\r\n",
        "GET / HTTP/1.1\r\nContent-Length: x\r\n\r\n",
        "GET / HTTP/1.1\r\nContent-Length: 5\r\n\r\nabcd",
        chunked,
        &format!("{chunked}x\r\n"),
        &format!("{chunked}5\r\nabc"),
        &format!("{chunked}3\r\nabc"),
        &long,
    ] {
        assert_eq!(ask(sent).0, None);
    }
    assert_eq!(ask(b"GET /\xFF HTTP/1.1\r\n\r\n").0, None);
}

#[test]
fn a_notice_goes_only_to_this_computer() {
    for (url, place) in [
        ("http://localhost", ("localhost", 80, "")),
        ("http://127.0.0.1:3000/a/b", ("127.0.0.1", 3000, "/a/b")),
        ("http://[::1]:81/", ("[::1]", 81, "/")),
        ("http://[::1]/", ("[::1]", 80, "/")),
    ] {
        assert_eq!(local(url), Some(place));
    }
    for url in [
        "",
        "https://localhost/",
        "http://example.com/",
        "http://localhost.example.com/",
        "http://localhost@example.com/",
        "http://localhost:80@example.com/",
        "http://10.0.0.1/",
        "http://localhost:99999/",
        "http://localhost/ x",
        "http://localhost/\r\nX: y",
    ] {
        assert_eq!(local(url), None, "{url}");
    }
}
