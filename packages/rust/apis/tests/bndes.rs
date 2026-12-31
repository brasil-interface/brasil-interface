//! Integration tests for the BNDES Dados Abertos CKAN v3 client over a local TCP stub.

use std::error::Error;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;

use brasil_interface_apis::bndes::{
    BndesDatasetSearchQuery, get_dataset, get_dataset_with, search_datasets, search_datasets_with,
};
use brasil_interface_apis::{ApiErrorKind, ClientOptions};

type TestResult = Result<(), Box<dyn Error>>;

const OK_ROW: &str = r#"{"id":"1","name":"n","title":"t","notes":null,"url":"","organization":null,"metadata_modified":null,"num_resources":0}"#;
const OK_RES: &str = r#"{"id":"r1","name":"CSV","format":"CSV","url":"","description":null,"size":null,"last_modified":null}"#;

fn search_tpl(row: &str) -> String {
    format!(r#"{{"success":true,"result":{{"count":21,"results":[{row}]}}}}"#)
}

fn ds_tpl(r: &str, notes: &str, url: &str, org: &str, lic: &str, mod_: &str) -> String {
    format!(
        r#"{{"success":true,"result":{{"id":"1","name":"n","title":"t","notes":{notes},"url":{url},"organization":{org},"license_title":{lic},"metadata_modified":{mod_},"tags":[{{"name":"a"}}],"resources":[{r}]}}}}"#
    )
}

fn serve(
    replies: Vec<(&'static str, String)>,
) -> Result<(String, thread::JoinHandle<()>), Box<dyn Error>> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let base_url = format!("http://{}", listener.local_addr()?);
    let handle = thread::spawn(move || {
        for (status, body) in replies {
            let Ok((mut stream, _)) = listener.accept() else {
                break;
            };
            let mut buf = [0u8; 2048];
            let _ = stream.read(&mut buf);
            let resp = format!(
                "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            let _ = stream.write_all(resp.as_bytes());
        }
    });
    Ok((base_url, handle))
}

fn opts(base_url: &str) -> ClientOptions {
    ClientOptions {
        base_url: Some(base_url.to_owned()),
        ..ClientOptions::default()
    }
}

#[test]
fn search_happy_and_malformed_shapes() -> TestResult {
    let replies = vec![
        ("200 OK", search_tpl(OK_ROW)),
        ("404 Not Found", "{}".to_owned()),
        ("200 OK", r#"{"success":false,"result":{}}"#.to_owned()),
        ("200 OK", r#"{"success":true,"result":{}}"#.to_owned()),
        (
            "200 OK",
            r#"{"success":true,"result":{"count":"bad","results":[]}}"#.to_owned(),
        ),
        (
            "200 OK",
            search_tpl(&OK_ROW.replace(r#""notes":null"#, r#""notes":1"#)),
        ),
        (
            "200 OK",
            search_tpl(&OK_ROW.replace(r#""url":"""#, r#""url":1"#)),
        ),
        (
            "200 OK",
            search_tpl(&OK_ROW.replace(r#""organization":null"#, r#""organization":1"#)),
        ),
        (
            "200 OK",
            search_tpl(&OK_ROW.replace(r#""metadata_modified":null"#, r#""metadata_modified":1"#)),
        ),
        (
            "200 OK",
            search_tpl(&OK_ROW.replace(r#""num_resources":0"#, r#""num_resources":"x""#)),
        ),
    ];
    let (base, handle) = serve(replies)?;
    let bad_page = BndesDatasetSearchQuery {
        query: "ok".to_owned(),
        page: Some(0),
    };
    assert_eq!(
        search_datasets(&bad_page).err().map(|e| e.kind),
        Some(ApiErrorKind::InvalidArgument)
    );
    let query = BndesDatasetSearchQuery {
        query: "ação b".to_owned(),
        page: None,
    };
    let page = search_datasets_with(&query, opts(&base))?;
    assert!(page.has_more);
    assert_eq!(page.items[0].link, None);
    for _ in 0..9 {
        assert!(search_datasets_with(&query, opts(&base)).is_err());
    }
    let _ = handle.join();
    Ok(())
}

#[test]
fn dataset_happy_404_and_malformed_shapes() -> TestResult {
    let mut replies = vec![
        ("404 Not Found", "{}".to_owned()),
        (
            "200 OK",
            ds_tpl(
                OK_RES,
                r#""d""#,
                r#""https://x""#,
                r#"{"title":"BNDES"}"#,
                r#""ODbL""#,
                r#""2026-01-01""#,
            ),
        ),
        ("500 Internal Server Error", "{}".to_owned()),
        ("200 OK", r#"{"success":false,"result":{}}"#.to_owned()),
        ("200 OK", r#"{"success":true,"result":{}}"#.to_owned()),
    ];
    for (old, new) in [
        (r#""url":"""#, r#""url":1"#),
        (r#""description":null"#, r#""description":1"#),
        (r#""size":null"#, r#""size":"x""#),
        (r#""last_modified":null"#, r#""last_modified":1"#),
    ] {
        replies.push((
            "200 OK",
            ds_tpl(
                &OK_RES.replace(old, new),
                "null",
                "null",
                "null",
                "null",
                "null",
            ),
        ));
    }
    for bad in [
        ("1", "null", "null", "null", "null"),
        ("null", "1", "null", "null", "null"),
        ("null", "null", "1", "null", "null"),
        ("null", "null", "null", "1", "null"),
        ("null", "null", "null", "null", "1"),
    ] {
        replies.push(("200 OK", ds_tpl(OK_RES, bad.0, bad.1, bad.2, bad.3, bad.4)));
    }
    let (base, handle) = serve(replies)?;
    assert_eq!(
        get_dataset("").err().map(|e| e.kind),
        Some(ApiErrorKind::InvalidArgument)
    );
    assert_eq!(
        get_dataset_with("n", opts("ftp://bad"))
            .err()
            .map(|e| e.kind),
        Some(ApiErrorKind::InvalidArgument)
    );
    assert!(get_dataset_with("missing", opts(&base))?.is_none());
    let ds = get_dataset_with("n", opts(&base))?.ok_or("expected dataset")?;
    assert_eq!(ds.organization.as_deref(), Some("BNDES"));
    assert_eq!(ds.resources[0].resource_link, None);
    for _ in 0..12 {
        assert!(get_dataset_with("n", opts(&base)).is_err());
    }
    let _ = handle.join();
    Ok(())
}
