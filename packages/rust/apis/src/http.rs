//! One call's client: its options, the GET with retries, and the reading of replies.

use std::fmt::{self, Write as _};
use std::net::Ipv6Addr;
use std::thread;
use std::time::{Duration, SystemTime};

use serde::de::DeserializeOwned;
use ureq::tls::TlsConfig;

use crate::{ApiError, ApiErrorKind, ClientOptions, calendar};

const TIMEOUT: Duration = Duration::from_secs(10);
/// A year. The HTTP library adds the timeout to a clock, which a much longer one overflows.
const LONGEST: Duration = Duration::from_hours(24 * 365);
/// Waits before the first and the second retry (C-NET-3).
const WAITS: [Duration; 2] = [Duration::from_secs(1), Duration::from_secs(2)];
const NOT_FOUND: u16 = 404;
const BAD_REQUEST: u16 = 400;
/// The most body bytes a 2xx or 404 reply may have (DEC-340).
const MAX_BODY: u64 = 32 * MEBIBYTE;
pub const MEBIBYTE: u64 = 1024 * 1024;
/// The longest wait a `Retry-After` gives, in seconds (DEC-343).
const MAX_WAIT: u64 = 2_147_483_647;
/// Characters that C-NET-2 allows and `http::Uri` refuses: each goes out percent-encoded (DEC-348).
const REFUSED_BY_URI: &str = "\"<>^`{|}";
const SHORT_DAYS: [&str; 7] = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
const LONG_DAYS: [&str; 7] = [
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday",
    "Saturday",
    "Sunday",
];

/// Where and how one call sends its requests. `function` is the spec id its errors carry.
pub struct Client {
    function: &'static str,
    base_url: String,
    agent: ureq::Agent,
    tls: Option<TlsConfig>,
}

/// A reply that is not a 429. The body is read only when the status is 2xx or 404.
pub struct Reply {
    pub status: u16,
    pub not_found: bool,
    pub body: String,
}

/// What a POST sends.
pub struct Form {
    pub authorization: Option<String>,
    pub content_type: &'static str,
    pub accept: &'static str,
    /// The `SOAPAction` header, with its quotes.
    pub soap_action: Option<&'static str>,
    pub body: String,
}

/// A 400 that the service sends for the caller's value: `invalid_input`, with the field and the rule
/// (brasilApi.R2). Without one, a 400 is `upstream`.
#[derive(Debug, Clone, Copy)]
pub struct Refusal {
    pub field: &'static str,
    pub rule: &'static str,
}

fn is_web_root(url: &str) -> bool {
    // The path goes at the end of the URL, so a query or a fragment would swallow it. A backslash
    // names another host in some parsers (DEC-348).
    !url.contains(['?', '#', '\\'])
        && url.parse::<ureq::http::Uri>().is_ok_and(|uri| {
            matches!(uri.scheme_str(), Some("http" | "https"))
                && uri.host().is_some_and(|host| !host.is_empty())
                && uri.authority().is_some_and(names_one_host)
                && !uri.path().split('/').any(is_dot_segment)
        })
}

/// One host and a port, as DEC-348 and DEC-350 read them: no user info, no `%` in the host, and a
/// port of 1 to 5 digits with no leading zero, up to 65535. An empty port is refused.
fn names_one_host(authority: &ureq::http::uri::Authority) -> bool {
    let text = authority.as_str();
    if text.contains(['@', '%']) {
        return false;
    }
    // A bracketed host is an IPv6 address (DEC-350), and only a port may follow its `]`.
    let literal_ok = text.strip_prefix('[').is_none_or(|rest| {
        rest.split_once(']')
            .is_some_and(|(literal, _)| literal.parse::<Ipv6Addr>().is_ok())
    });
    if !literal_ok {
        return false;
    }
    if text
        .split_once(']')
        .is_some_and(|(_, after)| !after.is_empty() && !after.starts_with(':'))
    {
        return false;
    }
    // The last `:` starts the port, unless a `]` comes after it (an IPv6 literal with no port).
    text.rfind(':')
        .filter(|&at| !text[at..].contains(']'))
        .is_none_or(|at| {
            let port = &text[at + 1..];
            !port.is_empty()
                && port.len() <= 5
                && port.bytes().all(|b| b.is_ascii_digit())
                && !port.starts_with('0')
                && port.parse::<u16>().is_ok()
        })
}

/// A `.` or `..` path segment, with its dots percent-encoded or not (DEC-348).
fn is_dot_segment(segment: &str) -> bool {
    let plain = segment.replace("%2e", ".").replace("%2E", ".");
    plain == "." || plain == ".."
}

impl Client {
    /// The client of a call. A timeout of 0, or a base URL that is not an absolute http(s) one, is
    /// `InvalidArgument` (C-NET-2).
    pub fn new(
        function: &'static str,
        default_url: &str,
        options: ClientOptions,
    ) -> Result<Self, ApiError> {
        let ClientOptions {
            base_url,
            timeout,
            user_agent,
        } = options;
        let timeout = timeout.unwrap_or(TIMEOUT);
        if timeout.is_zero() {
            return Err(ApiError::refused(
                ApiErrorKind::InvalidArgument,
                function,
                "timeout",
                "C-NET-2",
                "timeout must be above 0",
            ));
        }
        let base_url = encoded(&base_url.unwrap_or_else(|| default_url.to_owned()));
        if !is_web_root(&base_url) {
            return Err(ApiError::refused(
                ApiErrorKind::InvalidArgument,
                function,
                "baseUrl",
                "C-NET-2",
                "baseUrl must be an absolute http or https URL",
            ));
        }
        let user_agent = user_agent
            .unwrap_or_else(|| concat!("brasil-interface/", env!("CARGO_PKG_VERSION")).to_owned());
        // Anything else could start another header.
        if user_agent.trim_matches(' ').is_empty()
            || !user_agent.bytes().all(|b| matches!(b, b' '..=b'~'))
        {
            return Err(ApiError::refused(
                ApiErrorKind::InvalidArgument,
                function,
                "userAgent",
                "C-NET-2",
                "userAgent must be printable ASCII",
            ));
        }
        let agent = ureq::Agent::config_builder()
            .timeout_global(Some(timeout.min(LONGEST)))
            .user_agent(user_agent)
            .http_status_as_error(false)
            .max_redirects(0)
            .build()
            .into();
        Ok(Self {
            function,
            base_url: base_url.strip_suffix('/').unwrap_or(&base_url).to_owned(),
            agent,
            tls: None,
        })
    }

    /// The same client at another address, with its own TLS and no proxy.
    pub fn secured(self, base_url: String, tls: TlsConfig) -> Self {
        Self {
            base_url,
            tls: Some(tls),
            ..self
        }
    }

    /// An error of this call.
    pub fn error(&self, kind: ApiErrorKind, message: impl fmt::Display) -> ApiError {
        ApiError::new(kind, self.function, "C-ERR-2", message.to_string())
    }

    /// GET with the C-NET-3 retries. A 400 is `invalid_input` when `refusal` names its rule.
    pub fn get(&self, path: &str, refusal: Option<Refusal>) -> Result<Reply, ApiError> {
        let mut waits = WAITS.into_iter();
        loop {
            let (error, retry) = match self.request(path, refusal) {
                Ok(reply) => return Ok(reply),
                Err(failure) => failure,
            };
            match waits.next().filter(|_| retry) {
                Some(wait) => thread::sleep(wait),
                None => return Err(error),
            }
        }
    }

    /// One request, with no retry and no redirect: a POST when there is a form. A 429 fails here; any
    /// other status comes back. The flag of a failure says whether another try can help.
    pub fn send(
        &self,
        path: &str,
        form: Option<&Form>,
        max_body: u64,
    ) -> Result<Reply, (ApiError, bool)> {
        let url = format!("{}{path}", self.base_url);
        let sent = match form {
            None => self
                .agent
                .get(url)
                .header("accept", "application/json")
                .call(),
            Some(form) => {
                let post = self.agent.post(url).header("accept", form.accept);
                let post = match &form.authorization {
                    Some(value) => post.header("authorization", value),
                    None => post,
                };
                let post = match form.soap_action {
                    Some(value) => post.header("soapaction", value),
                    None => post,
                };
                let post = match &self.tls {
                    Some(tls) => post.config().tls_config(tls.clone()).proxy(None).build(),
                    None => post,
                };
                post.content_type(form.content_type).send(&form.body)
            }
        };
        let mut reply = sent.map_err(|e| self.transport(&e))?;
        let status = reply.status().as_u16();
        if status == 429 {
            // Two Retry-After headers give no wait (DEC-343).
            let mut headers = reply.headers().get_all("retry-after").iter();
            let retry_after = match (headers.next(), headers.next()) {
                (Some(value), None) => value.to_str().ok().and_then(retry_after),
                _ => None,
            };
            let error = self.error(ApiErrorKind::RateLimited, "HTTP 429");
            return Err((
                ApiError {
                    retry_after,
                    ..error
                },
                false,
            ));
        }
        let not_found = status == NOT_FOUND;
        if !(200..300).contains(&status) && !not_found {
            return Ok(Reply {
                status,
                not_found,
                body: String::new(),
            });
        }
        // At most `max_body` bytes, and valid UTF-8 (DEC-340, DEC-341).
        let bytes = reply
            .body_mut()
            .with_config()
            .limit(max_body)
            .read_to_vec()
            .map_err(|e| self.body(&e, max_body))?;
        let body = String::from_utf8(bytes).map_err(|_| {
            (
                self.error(ApiErrorKind::Upstream, "the reply is not UTF-8"),
                false,
            )
        })?;
        Ok(Reply {
            status,
            not_found,
            body,
        })
    }

    /// One GET, with its status checked.
    fn request(&self, path: &str, refusal: Option<Refusal>) -> Result<Reply, (ApiError, bool)> {
        let reply = self.send(path, None, MAX_BODY)?;
        self.checked(reply, refusal)
    }

    /// POST JSON with no retry (C-NET-3).
    pub fn post(&self, path: &str, body: &str) -> Result<Reply, ApiError> {
        let form = Form {
            authorization: None,
            content_type: "application/json",
            accept: "application/json",
            soap_action: None,
            body: body.to_owned(),
        };
        self.send(path, Some(&form), MAX_BODY)
            .and_then(|reply| self.checked(reply, None))
            .map_err(|(error, _)| error)
    }

    /// The reply when its status is 2xx or 404, else the error of the status.
    fn checked(&self, reply: Reply, refusal: Option<Refusal>) -> Result<Reply, (ApiError, bool)> {
        let status = reply.status;
        if let (BAD_REQUEST, Some(refusal)) = (status, refusal) {
            let error = ApiError::refused(
                ApiErrorKind::InvalidInput,
                self.function,
                refusal.field,
                refusal.rule,
                "HTTP 400",
            );
            return Err((error, false));
        }
        if !(200..300).contains(&status) && status != NOT_FOUND {
            let error = self.error(ApiErrorKind::Upstream, format_args!("HTTP {status}"));
            return Err((error, matches!(status, 502..=504)));
        }
        Ok(reply)
    }

    /// The error of a request that got no reply. The message is fixed: the error text holds the URL.
    fn transport(&self, error: &ureq::Error) -> (ApiError, bool) {
        let (kind, message) = if matches!(error, ureq::Error::Timeout(_)) {
            (ApiErrorKind::Timeout, "timeout")
        } else {
            (ApiErrorKind::Network, "network")
        };
        (self.error(kind, message), true)
    }

    /// The error of a body that could not be read. Over the limit is `upstream` with no retry (DEC-340).
    fn body(&self, error: &ureq::Error, max_body: u64) -> (ApiError, bool) {
        if matches!(error, ureq::Error::BodyExceedsLimit(_)) {
            let message = format_args!("the reply is over {} MiB", max_body / MEBIBYTE);
            return (self.error(ApiErrorKind::Upstream, message), false);
        }
        self.transport(error)
    }

    /// The JSON of a body, or `Upstream` when it does not have the expected shape.
    pub fn read<T: DeserializeOwned>(&self, body: &str) -> Result<T, ApiError> {
        serde_json::from_str(body).map_err(|e| {
            let message = format_args!("the reply has an unknown shape: {e}");
            self.error(ApiErrorKind::Upstream, message)
        })
    }

    /// GET, then the body of a 2xx reply. A 404 is `NotFound` under C-ERR-2.
    pub fn get_body(&self, path: &str, refusal: Option<Refusal>) -> Result<String, ApiError> {
        self.get_body_or_404(path, refusal, "C-ERR-2")
    }

    /// As [`Client::get_body`], with a 404 named by `rule` (for example `bcbPtax.R6`).
    pub fn get_body_or_404(
        &self,
        path: &str,
        refusal: Option<Refusal>,
        rule: &'static str,
    ) -> Result<String, ApiError> {
        let reply = self.get(path, refusal)?;
        if reply.not_found {
            return Err(ApiError {
                rule,
                ..self.error(ApiErrorKind::NotFound, "HTTP 404")
            });
        }
        Ok(reply.body)
    }
}

/// The URL with each character that `http::Uri` refuses written as its percent-encoding (DEC-348).
fn encoded(url: &str) -> String {
    let mut out = String::with_capacity(url.len());
    for c in url.chars() {
        if REFUSED_BY_URI.contains(c) {
            let _ = write!(out, "%{:02X}", c as u8);
        } else {
            out.push(c);
        }
    }
    out
}

/// How long a `Retry-After` header asks to wait: whole seconds, or an HTTP date. A date in the past
/// gives 0. Text in neither form gives nothing, and so does a wait over `MAX_WAIT` (C-NET-3, DEC-343).
fn retry_after(header: &str) -> Option<Duration> {
    let text = header.trim_matches([' ', '\t']);
    if text.bytes().all(|b| b.is_ascii_digit()) {
        return text
            .parse::<u64>()
            .ok()
            .filter(|seconds| *seconds <= MAX_WAIT)
            .map(Duration::from_secs);
    }
    let now = SystemTime::UNIX_EPOCH
        .elapsed()
        .unwrap_or_default()
        .as_secs();
    let today = i64::try_from(now / 86_400).unwrap_or_default();
    let until = http_date(text, calendar::civil(today).0)?;
    let wait = u64::try_from(until - i64::try_from(now).unwrap_or_default()).unwrap_or(0);
    (wait <= MAX_WAIT).then(|| Duration::from_secs(wait))
}

/// An HTTP date in one of the three formats of RFC 9110, section 5.6.7, as seconds since 1970.
fn http_date(text: &str, this_year: i64) -> Option<i64> {
    let parts: Vec<&str> = text.split(' ').collect();
    let day_of = |name: &str, names: &[&str]| names.contains(&name);
    match parts[..] {
        // Sun, 06 Nov 1994 08:49:37 GMT
        [weekday, day, month, year, time, "GMT"]
            if weekday
                .strip_suffix(',')
                .is_some_and(|d| day_of(d, &SHORT_DAYS)) =>
        {
            instant(year, month, day, time)
        }
        // Sunday, 06-Nov-94 08:49:37 GMT
        [weekday, date, time, "GMT"]
            if weekday
                .strip_suffix(',')
                .is_some_and(|d| day_of(d, &LONG_DAYS)) =>
        {
            let (day, rest) = date.split_once('-')?;
            let (month, year) = rest.split_once('-')?;
            instant(&full_year(year, this_year)?.to_string(), month, day, time)
        }
        // Sun Nov  6 08:49:37 1994, or Sun Nov 16 08:49:37 1994
        [weekday, month, "", day, time, year] if day_of(weekday, &SHORT_DAYS) => {
            instant(year, month, &format!("0{day}"), time)
        }
        [weekday, month, day, time, year] if day_of(weekday, &SHORT_DAYS) => {
            instant(year, month, day, time)
        }
        _ => None,
    }
}

/// A two-digit year is in this century, or in the last one when that would be more than 50 years
/// ahead (C-NET-3).
fn full_year(year: &str, this_year: i64) -> Option<i64> {
    let two = year.parse::<i64>().ok().filter(|_| year.len() == 2)?;
    let near = this_year - this_year % 100 + two;
    Some(if near > this_year + 50 {
        near - 100
    } else {
        near
    })
}

/// A date and a time of day, as seconds since 1970. The clock is hh:mm:ss with hh up to 23 and mm and
/// ss up to 59: a leap second gives nothing (DEC-344). The day must exist in its month.
fn instant(year: &str, month: &str, day: &str, time: &str) -> Option<i64> {
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    let month = 1 + MONTHS.iter().position(|m| *m == month)?;
    let day = calendar::parse("yyyy-mm-dd", &format!("{year}-{month:02}-{day}"))?;
    let parts: Vec<&str> = time.split(':').collect();
    let [h, min, s] = parts[..] else {
        return None;
    };
    // Exactly two digits, as the other clients read them.
    let part = |text: &str, most: i64| -> Option<i64> {
        if text.len() != 2 || !text.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        text.parse::<i64>().ok().filter(|n| *n <= most)
    };
    Some(day * 86_400 + part(h, 23)? * 3600 + part(min, 59)? * 60 + part(s, 59)?)
}

#[cfg(test)]
mod tests;
