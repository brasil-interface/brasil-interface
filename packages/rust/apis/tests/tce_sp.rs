//! Tests for `brasil_interface_apis::tce_sp`.

use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;

use brasil_interface_apis::{ApiErrorKind, ClientOptions, tce_sp};

type TestResult = Result<(), Box<dyn std::error::Error>>;

fn serve_once(status: &str, body: &str) -> Result<(String, thread::JoinHandle<String>), String> {
    let listener = TcpListener::bind("127.0.0.1:0").map_err(|e| e.to_string())?;
    let addr = listener.local_addr().map_err(|e| e.to_string())?;
    let body = body.to_owned();
    let status = status.to_owned();
    let handle = thread::spawn(move || {
        let Ok((mut stream, _)) = listener.accept() else {
            return String::new();
        };
        let mut buf = [0u8; 1024];
        let n = stream.read(&mut buf).unwrap_or(0);
        let req = String::from_utf8_lossy(buf.get(..n).unwrap_or(&[])).into_owned();
        let reply = format!(
            "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        let _ = stream.write_all(reply.as_bytes());
        req
    });
    Ok((format!("http://{addr}"), handle))
}

#[test]
fn lists_municipalities_sorted_by_slug() -> TestResult {
    let (base, handle) = serve_once(
        "200 OK",
        r#"[{"municipio":"vila-verde","municipio_extenso":"Vila Verde"},{"municipio":"aguas-de-teste","municipio_extenso":"Águas de Teste"}]"#,
    )?;
    let rows = tce_sp::list_municipalities_with(ClientOptions {
        base_url: Some(base),
        ..ClientOptions::default()
    })?;
    let req = handle.join().map_err(|_| "join failed")?;
    assert!(req.starts_with("GET /api/json/municipios "));
    assert_eq!(
        rows.first().map(|r| r.slug.as_str()),
        Some("aguas-de-teste")
    );
    assert_eq!(rows.get(1).map(|r| r.slug.as_str()), Some("vila-verde"));
    Ok(())
}

#[test]
fn lists_revenues_preserving_verbatim_brazilian_amounts() -> TestResult {
    let (base, handle) = serve_once(
        "200 OK",
        r#"[{"orgao":"PREF","mes":"Janeiro","ds_fonte_recurso":"01","ds_cd_aplicacao_fixo":"110","ds_alinea":"Taxa &quot;X&quot;","ds_subalinea":"","vl_arrecadacao":"3.792,38"}]"#,
    )?;
    let query = tce_sp::RevenueQuery {
        municipality: "  MUNICIPIO-ALFA ".to_owned(),
        year: 2024,
        month: 1,
    };
    let rows = tce_sp::list_revenues_with(
        &query,
        ClientOptions {
            base_url: Some(base),
            ..ClientOptions::default()
        },
    )?;
    let req = handle.join().map_err(|_| "join failed")?;
    assert!(req.starts_with("GET /api/json/receitas/municipio-alfa/2024/1 "));
    assert_eq!(rows.len(), 1);
    assert_eq!(rows.first().map(|r| r.amount.as_str()), Some("3.792,38"));
    assert_eq!(
        rows.first().map(|r| r.heading.as_str()),
        Some("Taxa &quot;X&quot;")
    );
    Ok(())
}

#[test]
fn validates_query_before_request() {
    for (municipality, year, month, field) in [
        (String::new(), 2024, 1, "municipality"),
        ("a".repeat(257), 2024, 1, "municipality"),
        // 256 code points before the trim are accepted, so the year is the first error.
        (format!("{:<256}", "alfa"), 2013, 1, "year"),
        (format!("{:<257}", "alfa"), 2013, 1, "municipality"),
        ("../admin".to_owned(), 2024, 1, "municipality"),
        ("alfa".to_owned(), 2013, 1, "year"),
        ("alfa".to_owned(), 2101, 1, "year"),
        ("alfa".to_owned(), 2024, 0, "month"),
        ("alfa".to_owned(), 2024, 13, "month"),
    ] {
        let query = tce_sp::RevenueQuery {
            municipality,
            year,
            month,
        };
        let Some(err) = tce_sp::list_revenues(&query).err() else {
            panic!("expected invalid query error");
        };
        assert_eq!(err.kind, ApiErrorKind::InvalidArgument);
        assert_eq!(err.field, Some(field));
        assert_eq!(err.rule, "tceSp.R2");
    }
}

#[test]
fn checks_options_before_query() {
    let query = tce_sp::RevenueQuery {
        municipality: "../admin".to_owned(),
        year: 2024,
        month: 1,
    };
    let Some(err) = tce_sp::list_revenues_with(
        &query,
        ClientOptions {
            timeout: Some(std::time::Duration::ZERO),
            ..ClientOptions::default()
        },
    )
    .err() else {
        panic!("expected invalid timeout error");
    };
    assert_eq!(err.kind, ApiErrorKind::InvalidArgument);
    assert_eq!(err.field, Some("timeout"));
}
