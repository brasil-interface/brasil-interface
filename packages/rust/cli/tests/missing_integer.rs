//! A record whose integer field is missing goes to the library with a value the library refuses, so the error of an
//! earlier field comes first (DEC-366), and no request is sent.

use std::error::Error;
use std::io::{BufRead, BufReader, Write};
use std::net::TcpListener;
use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;

use brasili::call::{self, Failure, Request};
use serde_json::{Map, Value, json};

type TestResult = Result<(), Box<dyn Error>>;

/// The field the error names, and its rule.
fn refused(
    id: &str,
    record: Value,
    options: &Map<String, Value>,
) -> Option<(String, &'static str)> {
    let args = [record];
    let error = call::run(&Request {
        id,
        args: &args,
        options,
    })
    .err()?;
    let rule = error.rule();
    match error {
        Failure::Request { field, .. } => Some((field?, rule)),
        Failure::Library { field, .. } => Some((field?.to_owned(), rule)),
        Failure::Unsent { .. } => None,
    }
}

#[test]
fn a_missing_integer_does_not_hide_the_error_of_an_earlier_field() {
    for (id, record, field, rule) in [
        (
            "siconfi.getRreo",
            json!({ "year": 0, "entityCode": 35 }),
            "year",
            "siconfi.R4",
        ),
        (
            "tceSp.listRevenues",
            json!({ "municipality": "", "year": 2024 }),
            "municipality",
            "tceSp.R2",
        ),
        // Two missing: the first of them, unless an earlier field is wrong.
        (
            "siconfi.getRreo",
            json!({ "year": 2024 }),
            "period",
            "siconfi.R4",
        ),
        (
            "siconfi.getRreo",
            json!({ "year": 0 }),
            "year",
            "siconfi.R4",
        ),
        (
            "tceSp.listRevenues",
            json!({ "municipality": "" }),
            "municipality",
            "tceSp.R2",
        ),
        // A missing field comes before a wrong one that is after it.
        (
            "siconfi.getRreo",
            json!({ "period": 9, "entityCode": 35 }),
            "year",
            "siconfi.R4",
        ),
        // Text where the integer goes is wrong too, the empty text included.
        (
            "siconfi.getRreo",
            json!({ "year": 0, "period": "", "entityCode": 35 }),
            "year",
            "siconfi.R4",
        ),
        (
            "siconfi.getRreo",
            json!({ "year": 0, "period": null, "entityCode": 35 }),
            "year",
            "siconfi.R4",
        ),
        // The library checks the distance before the axles (freight.R2, freight.R4).
        (
            "freight.calculate",
            json!({ "date": "2026-12-01", "table": "A", "cargo": "granel_solido", "distanceKm": "0" }),
            "distanceKm",
            "freight.R2",
        ),
    ] {
        let want = Some((field.to_owned(), rule));
        assert_eq!(
            refused(id, record.clone(), &Map::new()),
            want,
            "{id} {record}"
        );
    }
}

#[test]
fn a_missing_integer_is_named_and_no_request_is_sent() -> TestResult {
    let host = TcpListener::bind("127.0.0.1:0")?;
    let address = host.local_addr()?;
    let requests = Arc::new(AtomicUsize::new(0));
    let counter = Arc::clone(&requests);
    // Counts each connection before it answers, and a 404 is not tried again.
    thread::spawn(move || {
        for mut stream in host.incoming().flatten() {
            counter.fetch_add(1, Ordering::SeqCst);
            let head = BufReader::new(&stream).lines().map_while(Result::ok);
            head.take_while(|line| !line.is_empty()).for_each(drop);
            let _ = stream.write_all(
                b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            );
        }
    });
    let options = json!({ "baseUrl": format!("http://{address}"), "timeout": 5 });
    let options = options.as_object().ok_or("options")?;
    let rreo = json!({ "year": 2024, "period": 1, "entityCode": 35 });
    let rgf = json!({ "year": 2024, "period": 1, "entityCode": 35, "power": "E" });
    let dca = json!({ "year": 2023, "entityCode": 35 });
    let tenders = json!({ "startDate": "2026-01-01", "endDate": "2026-01-31", "modality": 6 });
    let revenues = json!({ "municipality": "campinas", "year": 2024, "month": 1 });
    for (id, record) in [
        ("siconfi.getRreo", rreo),
        ("siconfi.getRgf", rgf),
        ("siconfi.getDca", dca),
        ("pncp.listTenders", tenders),
        ("tceSp.listRevenues", revenues),
    ] {
        // The whole record is good, so it is sent.
        assert_eq!(refused(id, record.clone(), options), None, "{id}");
        assert_eq!(requests.swap(0, Ordering::SeqCst), 1, "{id}");
        let fields = record.as_object().ok_or("record")?;
        for name in fields
            .iter()
            .filter(|(_, v)| v.is_i64())
            .map(|(name, _)| name)
        {
            let mut less = fields.clone();
            less.remove(name);
            let named = refused(id, Value::Object(less), options).map(|(field, _)| field);
            assert_eq!(named.as_ref(), Some(name), "{id}");
            assert_eq!(requests.load(Ordering::SeqCst), 0, "{id} without {name}");
        }
    }
    Ok(())
}
