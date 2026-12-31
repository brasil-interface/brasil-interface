//! The little of HTTP/1.1 the simulators need: one request per connection, and a notice sent to a
//! server on this computer.

use serde_json::Value;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream, ToSocketAddrs};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

/// The most a request can have, head and body.
const LIMIT: u64 = 1_048_576;
const PATIENCE: Duration = Duration::from_secs(5);
/// How long a client may stop in the middle of a request.
const CLIENT_PATIENCE: Duration = Duration::from_secs(10);

/// A request, with its path cut at each `/` and decoded.
#[derive(Debug, PartialEq, Eq)]
pub struct Request {
    pub method: String,
    pub path: Vec<String>,
    /// As it came: [`pairs`] reads it.
    pub query: String,
    /// The `Authorization` header, or empty.
    pub authorization: String,
    pub body: Vec<u8>,
}

/// The status and the JSON of an answer. A null has no body.
#[derive(Debug)]
pub struct Answer {
    pub status: u16,
    pub body: Value,
}

/// A body to post to the address a client registered.
#[derive(Debug)]
pub struct Notice {
    pub url: String,
    pub body: Value,
}

/// Answers each connection on its own thread.
pub fn serve(listener: &TcpListener, attend: impl Fn(TcpStream) + Send + Sync + 'static) -> ! {
    let attend = Arc::new(attend);
    loop {
        // A connection that fails before it starts has no one to answer.
        listener.accept().into_iter().for_each(|(stream, _)| {
            // A client that stops in the middle frees its thread.
            _ = stream.set_read_timeout(Some(CLIENT_PATIENCE));
            let attend = Arc::clone(&attend);
            thread::spawn(move || attend(stream));
        });
    }
}

/// The request on the stream, or `None` when it is not HTTP, is over 1 MiB, or comes from a web page:
/// a page open in the browser can reach this computer, and must not drive the simulator.
pub fn read(stream: &mut (impl Read + Write)) -> Option<Request> {
    let mut input = BufReader::new(stream.take(LIMIT));
    let first = line(&mut input)?;
    let (method, rest) = first.split_once(' ')?;
    let target = rest.split(' ').next().unwrap_or_default();
    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    let mut authorization = String::new();
    let (mut length, mut chunked, mut expect_continue) = (0, false, false);
    loop {
        let header = line(&mut input)?;
        if header.is_empty() {
            break;
        }
        let (name, value) = header.split_once(':')?;
        match name.to_ascii_lowercase().as_str() {
            "origin" => return None,
            // A page can point its own name at 127.0.0.1 (DNS rebinding).
            "host" => _ = local(&format!("http://{}", value.trim().to_ascii_lowercase()))?,
            "authorization" => value.trim().clone_into(&mut authorization),
            "content-length" => length = value.trim().parse().ok()?,
            "transfer-encoding" => chunked = true,
            // Defer 100-continue until all headers (including Origin/Host) are checked.
            "expect" if value.trim().eq_ignore_ascii_case("100-continue") => {
                expect_continue = true;
            }
            _ => {}
        }
    }
    if expect_continue {
        _ = write!(input.get_mut().get_mut(), "HTTP/1.1 100 Continue\r\n\r\n");
    }
    let mut body = Vec::new();
    if chunked {
        loop {
            let size = line(&mut input)?;
            let size = size.split(';').next().unwrap_or_default().trim();
            let size = u64::from_str_radix(size, 16).ok()?;
            if size == 0 {
                break;
            }
            take(&mut input, size, &mut body)?;
            line(&mut input)?;
        }
    } else {
        take(&mut input, length, &mut body)?;
    }
    Some(Request {
        method: method.to_owned(),
        path: path.split('/').skip(1).map(decoded).collect(),
        query: query.to_owned(),
        authorization,
        body,
    })
}

/// The names and values of a query, decoded. A `+` stays a `+`.
pub fn pairs(query: &str) -> Vec<(String, String)> {
    query
        .split('&')
        .filter_map(|pair| pair.split_once('='))
        .map(|(name, value)| (decoded(name), decoded(value)))
        .collect()
}

/// A line without its line break, or `None` at the end of the input.
fn line(input: &mut impl BufRead) -> Option<String> {
    let mut text = String::new();
    input.read_line(&mut text).ok()?;
    let text = text.strip_suffix('\n')?;
    Some(text.strip_suffix('\r').unwrap_or(text).to_owned())
}

/// The next `size` bytes, or `None` when the input ends before.
fn take(input: &mut impl Read, size: u64, body: &mut Vec<u8>) -> Option<()> {
    let read = input.take(size).read_to_end(body);
    read.is_ok_and(|read| u64::try_from(read) == Ok(size))
        .then_some(())
}

/// The text of a part of the address, with each `%XX` as its byte.
fn decoded(text: &str) -> String {
    let mut parts = text.split('%');
    let mut bytes = parts.next().unwrap_or_default().as_bytes().to_vec();
    for part in parts {
        let code = part
            .get(..2)
            .and_then(|hex| u8::from_str_radix(hex, 16).ok());
        bytes.push(code.unwrap_or(b'%'));
        let rest = if code.is_some() {
            part.get(2..)
        } else {
            Some(part)
        };
        bytes.extend_from_slice(rest.unwrap_or_default().as_bytes());
    }
    String::from_utf8_lossy(&bytes).into_owned()
}

/// Writes the answer. A client that went away is not an error. Every answer says it is simulated.
pub fn answer(stream: &mut impl Write, answer: &Answer) {
    let (reason, kind) = match answer.status {
        200 => ("OK", "application/json"),
        201 => ("Created", "application/json"),
        204 => ("No Content", "application/json"),
        404 => ("Not Found", "application/problem+json"),
        _ => ("Bad Request", "application/problem+json"),
    };
    let body = if answer.body.is_null() {
        String::new()
    } else {
        answer.body.to_string()
    };
    let headers = if answer.status == 204 {
        String::new()
    } else {
        format!("Content-Type: {kind}\r\nContent-Length: {}\r\n", body.len())
    };
    send(
        stream,
        &format!("{} {reason}", answer.status),
        &headers,
        &body,
    );
}

/// Writes an answer from its parts. Each header ends with its line break.
pub fn send(stream: &mut impl Write, status: &str, headers: &str, body: &str) {
    let head = format!(
        "HTTP/1.1 {status}\r\n{headers}X-Simulador: brasil-interface\r\nConnection: close\r\n\r\n"
    );
    _ = stream.write_all((head + body).as_bytes());
}

/// Ends the answer to a request that was not read to its end. What is left is read and dropped: to
/// close over it would reset the connection, and the client could lose the answer.
pub fn drain(stream: &mut TcpStream) {
    _ = stream.shutdown(Shutdown::Write);
    _ = io::copy(&mut stream.take(LIMIT), &mut io::sink());
}

/// The host, the port and the path of an `http://` address on this computer. The simulator calls no
/// other computer.
pub fn local(url: &str) -> Option<(&'static str, u16, &str)> {
    if url.contains(|c: char| c.is_control() || c.is_whitespace()) {
        return None;
    }
    let rest = url.strip_prefix("http://")?;
    let (place, path) = rest.split_at(rest.find('/').unwrap_or(rest.len()));
    let place = place.to_ascii_lowercase();
    let mut names = ["localhost", "127.0.0.1", "[::1]"].into_iter();
    names.find_map(|name| {
        let port = place.strip_prefix(name)?;
        let port = if port.is_empty() { ":80" } else { port };
        let port = port.strip_prefix(':')?.parse().ok()?;
        Some((name, port, path))
    })
}

/// Posts the notice and gives the status line of the answer, or what went wrong.
pub fn notify(notice: &Notice) -> String {
    let (host, port, path) = local(&notice.url).unwrap_or_default();
    let body = notice.body.to_string();
    let request = format!(
        "POST {path} HTTP/1.1\r\nHost: {host}:{port}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nX-Simulador: brasil-interface\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    let sent = format!("{host}:{port}")
        .to_socket_addrs()
        // `localhost` can be 127.0.0.1 and ::1, and the server can listen on one of them. IPv4 goes
        // first, where most listen: another program can hold the same port of ::1.
        .and_then(|addresses| {
            let mut own: Vec<_> = addresses.filter(|a| a.ip().is_loopback()).collect();
            own.sort_unstable();
            TcpStream::connect(own.as_slice())
        })
        .and_then(|mut stream| {
            _ = stream.set_read_timeout(Some(PATIENCE));
            stream.write_all(request.as_bytes()).map(|()| stream)
        });
    match sent {
        Ok(stream) => line(&mut BufReader::new(stream.take(LIMIT)))
            .unwrap_or_else(|| "no answer".to_owned())
            .chars()
            .filter(|c| !c.is_control())
            .collect(),
        Err(error) => error.to_string(),
    }
}

#[cfg(test)]
mod tests;
