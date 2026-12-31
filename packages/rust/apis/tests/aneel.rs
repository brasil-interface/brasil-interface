//! Integration tests for `brasil_interface_apis::aneel` against a local HTTP socket.

use std::error::Error;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;

use brasil_interface_apis::aneel::{
    AneelDatasetSearchQuery, list_tariff_flags, list_tariff_flags_with, search_datasets,
    search_datasets_with,
};
use brasil_interface_apis::{ApiErrorKind, ClientOptions};
use serde_json::json;

type TestResult = Result<(), Box<dyn Error>>;

fn serve_once(body: &str) -> Result<String, Box<dyn Error>> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let url = format!("http://127.0.0.1:{}", listener.local_addr()?.port());
    let reply = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    thread::spawn(move || {
        if let Ok((mut stream, _)) = listener.accept() {
            let mut buf = [0_u8; 1024];
            let _ = stream.read(&mut buf);
            let _ = stream.write_all(reply.as_bytes());
        }
    });
    Ok(url)
}

#[test]
fn default_wrappers_validate_before_network() {
    assert_eq!(
        list_tariff_flags(0).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    let empty = AneelDatasetSearchQuery {
        query: "   ".to_owned(),
        page: None,
    };
    assert_eq!(
        search_datasets(&empty).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
}

#[test]
fn rejects_bad_reply_fields_over_http() -> TestResult {
    let opts = |url: String| ClientOptions {
        base_url: Some(url),
        ..ClientOptions::default()
    };
    let bad_flags = [
        r#"{"success":true,"result":{"total":"bad","records":[]}}"#,
        r#"{"success":true,"result":{"total":1,"records":[{"_id":"bad","DatGeracaoConjuntoDados":"2026-12-01","DatCompetencia":"2026-12-01","NomBandeiraAcionada":"Verde","VlrAdicionalBandeira":",00"}]}}"#,
        r#"{"success":true,"result":{"total":1,"records":[{"_id":1,"DatGeracaoConjuntoDados":"2026-12-01","DatCompetencia":"2026-02-30","NomBandeiraAcionada":"Verde","VlrAdicionalBandeira":",00"}]}}"#,
    ];
    for body in bad_flags {
        let url = serve_once(body)?;
        assert_eq!(
            list_tariff_flags_with(1, opts(url)).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }
    let err_url = serve_once(r#"{"success":false,"result":{}}"#)?;
    let query = AneelDatasetSearchQuery {
        query: "energia".to_owned(),
        page: None,
    };
    assert_eq!(
        search_datasets_with(&query, opts(err_url))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
    let good = json!({
        "id": "ds-1", "name": "demo", "title": "Demo",
        "notes": null, "organization": null, "num_resources": 0,
        "metadata_modified": null, "license_title": null
    });
    for (field, val) in [
        ("notes", json!(1)),
        ("organization", json!("bad")),
        ("organization", json!({"title": 5})),
        ("num_resources", json!("bad")),
        ("metadata_modified", json!(1)),
        ("license_title", json!(1)),
    ] {
        let mut row = good.clone();
        row[field] = val;
        let body = json!({
            "success": true, "result": { "count": 1, "results": [row] }
        })
        .to_string();
        let url = serve_once(&body)?;
        assert_eq!(
            search_datasets_with(&query, opts(url)).unwrap_err().kind,
            ApiErrorKind::Upstream,
            "{field}"
        );
    }
    Ok(())
}
