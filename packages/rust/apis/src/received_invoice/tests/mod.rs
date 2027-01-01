//! What every language must answer alike. What only Rust is asked is in `wire` and `secret`.

mod certificates;
mod secret;
mod server;
mod support;
mod wire;

use serde_json::{Value, json};
use ureq::tls::RootCerts;

use self::certificates::INVENTED;
use self::server::{Fake, reply, saying};
use self::support::{
    CASES, body_of, compared, list, list_request, mark, options_for, options_of, returned, run,
    runs,
};
use super::{PATH, Query, prepare};

/// The reply that has no documents.
fn empty() -> String {
    reply(200, &[], CASES["texts"]["empty"].as_str().unwrap())
}

/// Bad arguments stop before any request, and good ones send this one (`receivedInvoice.R2` to `R4`).
#[test]
fn shared_arguments() {
    let cases: Vec<_> = list("arguments").iter().filter(|case| runs(case)).collect();
    assert!(cases.len() > 100, "{} cases", cases.len());
    support::check_all(&cases, |case| {
        let server = Fake::new(saying(empty()));
        let options = options_for(&server, &case["options"]);
        let result = run(case["fn"].as_str().unwrap(), &case["request"], options);
        let checked = match (&result, &case["expect"]["error"]) {
            (Ok(_), Value::Null) => sent(&server, case["expect"]["sends"].as_str().unwrap()),
            (Err(error), wanted) if !wanted.is_null() && server.seen().is_empty() => {
                compared(error, wanted)
            }
            _ => Err(format!("{result:?}, {:?}", server.seen())),
        };
        checked.map_err(|why| format!("{}: {why}", case["id"]))
    });
}

fn sent(server: &Fake, content: &str) -> Result<(), String> {
    let wanted = &CASES["request"];
    let [seen] = &server.seen()[..] else {
        return Err(format!("{} requests", server.seen().len()));
    };
    let text = |name: &str| wanted[name].as_str().unwrap();
    let headers = wanted["headers"].as_object().unwrap();
    let same = seen.start == format!("{} {} HTTP/1.1", text("method"), text("path"))
        && seen.body == text("body").replacen(&mark("content"), content, 1)
        && headers
            .iter()
            .all(|(name, value)| seen.headers[&name.to_lowercase()] == *value)
        && seen.client == INVENTED.company.der;
    same.then_some(()).ok_or_else(|| format!("sent {seen:?}"))
}

/// The address is one of a closed list (`receivedInvoice.R1`). `prepare` sends nothing.
#[test]
fn shared_addresses() {
    let cases: Vec<_> = list("addresses").iter().filter(|case| runs(case)).collect();
    support::check_all(&cases, |case| {
        let options = case["options"].as_object().cloned().unwrap_or_default();
        let request = list_request(&case["request"]);
        let result = prepare(Query::Since, &request.company, "0", options_of(&options));
        let wanted = &case["expect"];
        let checked = match result {
            Err(error) => compared(&error, &wanted["error"]),
            Ok(call) => {
                let roots = match call.tls.root_certs() {
                    RootCerts::Specific(roots) => {
                        roots.len() == 1 && roots[0].der() == INVENTED.server_root.der
                    }
                    roots => {
                        matches!(roots, RootCerts::WebPki)
                            && options.get("baseUrl").is_none_or(Value::is_null)
                    }
                };
                let url = format!("{}{PATH}", call.base_url);
                (url == wanted["url"] && roots && !call.tls.disable_verification())
                    .then_some(())
                    .ok_or_else(|| format!("{url}, {:?}", call.tls))
            }
        };
        checked.map_err(|why| format!("{}: {why}", case["id"]))
    });
}

/// Each reply gives this result or error, with one request (`receivedInvoice.R4` to `R10`).
#[test]
fn shared_replies() {
    let cases: Vec<_> = list("replies")
        .iter()
        .flat_map(|case| {
            let functions = case["expect"].as_object().unwrap();
            functions.iter().map(move |expect| (case, expect))
        })
        .collect();
    support::check_all(&cases, |(case, (function, wanted))| {
        let recipe = &case["reply"];
        let headers = recipe["headers"].as_object().into_iter().flatten();
        let headers: Vec<_> = headers
            .map(|(name, value)| (name.as_str(), value.as_str().unwrap()))
            .collect();
        let status = recipe["status"].as_u64().unwrap_or(200);
        let server = Fake::new(saying(reply(status, &headers, &body_of(recipe))));
        let request = case.get("request").cloned().unwrap_or_else(|| json!({}));
        let result = run(function, &request, options_for(&server, &Value::Null));
        let checked = match (&result, &wanted["error"]) {
            _ if server.seen().len() != 1 => Err(format!("{} requests", server.seen().len())),
            (Err(error), wanted) => compared(error, wanted),
            (Ok(got), Value::Null) if *got == returned(recipe, &wanted["returns"]) => Ok(()),
            (Ok(got), _) => Err(format!("{:.2000}", got.to_string())),
        };
        checked.map_err(|why| format!("{} {function}: {why}", case["id"]))
    });
}
