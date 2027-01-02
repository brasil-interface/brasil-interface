//! The client against raw replies from a local socket, the cases that need a reply the fixtures cannot give: a body that
//! stalls after its headers, a body cut before its last chunk, two Retry-After headers, a byte order mark.

use brasil_interface_apis::{
    ApiErrorKind, ClientOptions, aneel, bcb_focus, bcb_ptax, bndes, brasil_api, cep, ibge,
    ipeadata, siconfi, tcu,
};
use std::error::Error;
use std::io::{BufRead, BufReader, Write};
use std::net::{SocketAddr, TcpListener};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

type TestResult = Result<(), Box<dyn Error>>;

fn fake(
    reply: impl AsRef<[u8]> + Send + 'static,
) -> std::io::Result<(SocketAddr, mpsc::Receiver<String>)> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let address = listener.local_addr()?;
    let (sender, lines) = mpsc::channel();
    thread::spawn(move || {
        for mut stream in listener.incoming().flatten() {
            let mut line = String::new();
            let mut reader = BufReader::new(&stream);
            let _ = reader.read_line(&mut line);
            // Read the headers too: closing with unread data resets the connection.
            let mut rest = String::new();
            while reader.read_line(&mut rest).is_ok_and(|n| n > 2) {
                rest.clear();
            }
            let _ = sender.send(line);
            let _ = stream.write_all(reply.as_ref());
        }
    });
    Ok((address, lines))
}

fn at(address: SocketAddr) -> ClientOptions {
    ClientOptions {
        base_url: Some(format!("http://{address}")),
        ..ClientOptions::default()
    }
}
/// A reply that stops after its headers and some of its body, and keeps the connection open.
fn stalled(reply: &'static str) -> std::io::Result<SocketAddr> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let address = listener.local_addr()?;
    thread::spawn(move || {
        for mut stream in listener.incoming().flatten() {
            let mut reader = BufReader::new(&stream);
            let mut line = String::new();
            let _ = reader.read_line(&mut line);
            let mut rest = String::new();
            while reader.read_line(&mut rest).is_ok_and(|n| n > 2) {
                rest.clear();
            }
            let _ = stream.write_all(reply.as_bytes());
            thread::sleep(Duration::from_secs(3));
        }
    });
    Ok(address)
}

#[test]
fn an_error_whose_body_stalls_is_decided_by_its_status_at_once() -> TestResult {
    let cases = [
        (
            "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 100\r\n\r\nx",
            ApiErrorKind::Upstream,
        ),
        (
            "HTTP/1.1 429 Too Many Requests\r\nRetry-After: 7\r\nContent-Length: 100\r\n\r\nx",
            ApiErrorKind::RateLimited,
        ),
    ];
    for (reply, kind) in cases {
        let options = ClientOptions {
            timeout: Some(Duration::from_secs(1)),
            ..at(stalled(reply)?)
        };
        let started = Instant::now();
        let error = brasil_api::banks_with(options).err().ok_or("banks")?;
        assert_eq!(error.kind, kind, "{reply}");
        assert!(started.elapsed() < Duration::from_millis(900), "{reply}");
    }
    Ok(())
}

#[test]
fn a_chunked_body_without_its_last_chunk_is_a_network_error_after_two_retries() -> TestResult {
    let reply = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\n[\"a\"]\r\n";
    let (address, lines) = fake(reply)?;
    let error = ibge::list_states_with(at(address)).err().ok_or("states")?;
    assert_eq!(error.kind, ApiErrorKind::Network);
    assert_eq!(lines.try_iter().count(), 3);
    Ok(())
}

#[test]
fn a_body_that_starts_with_a_byte_order_mark_is_upstream_and_is_not_asked_again() -> TestResult {
    let (address, lines) =
        fake(&b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\n\xEF\xBB\xBF[]"[..])?;
    let error = ibge::list_states_with(at(address)).err().ok_or("states")?;
    assert_eq!(error.kind, ApiErrorKind::Upstream);
    assert_eq!(lines.try_iter().count(), 1);
    Ok(())
}

#[test]
fn two_retry_after_headers_give_no_wait() -> TestResult {
    let reply = "HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\nRetry-After: 40\r\n\
                 Content-Length: 0\r\n\r\n";
    let (address, _) = fake(reply)?;
    let error = brasil_api::banks_with(at(address)).err().ok_or("banks")?;
    assert_eq!(error.kind, ApiErrorKind::RateLimited);
    assert_eq!(error.retry_after, None);
    Ok(())
}

#[test]
fn a_base_url_the_spec_refuses_is_invalid_argument_before_any_request() -> TestResult {
    const EMPTY: &str = "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n{}";
    let (address, lines) = fake(EMPTY)?;
    let port = address.port();
    for url in [
        format!("http://user:secret@{address}"),
        format!("http://@{address}"),
        format!("http://{address}\\@127.0.0.2:1"),
        format!("http://{address}/a\\b"),
        format!("http://{address}/a/../b"),
        format!("http://{address}/./b"),
        format!("http://{address}/%2e%2E/b"),
        "http://127.0.0.1:".to_owned(),
        format!("http://127.0.0.1:0{port}"),
        "http://127.0.0.1:65536".to_owned(),
        "http://127.0.0.1:123456".to_owned(),
        format!("http://a%41.example:{port}"),
        format!("http://[fe80::1%25eth0]:{port}"),
        format!("http://[::1]x:{port}"),
        format!("http://[abc]:{port}"),
    ] {
        let options = ClientOptions {
            base_url: Some(url.clone()),
            ..ClientOptions::default()
        };
        let error = brasil_api::banks_with(options).err().ok_or("banks")?;
        assert_eq!(error.kind, ApiErrorKind::InvalidArgument, "{url}");
        assert!(!error.to_string().contains("secret"), "{url}");
        assert!(lines.try_recv().is_err(), "{url} reached the network");
    }
    Ok(())
}

#[test]
fn a_value_over_256_code_points_is_refused_before_the_trim_and_any_request() -> TestResult {
    const EMPTY: &str = "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n{}";
    let (address, lines) = fake(EMPTY)?;
    // 257 code points: the trim would leave a valid code, but the count comes first (C-NORM-8).
    let code = format!("{}3550308", " ".repeat(250));
    let error = ibge::get_municipality_with(&code, at(address))
        .err()
        .ok_or("code")?;
    assert_eq!(
        (error.kind, error.rule),
        (ApiErrorKind::InvalidArgument, "ibge.R2")
    );
    let currency = format!("{}USD", " ".repeat(254));
    let error = bcb_ptax::get_rate_with(&currency, "2024-03-15", at(address))
        .err()
        .ok_or("currency")?;
    assert_eq!(
        (error.kind, error.rule),
        (ApiErrorKind::InvalidArgument, "bcbPtax.R1")
    );
    let indicator = format!("{}IPCA", " ".repeat(254));
    let error = bcb_focus::get_expectations_with(&indicator, at(address))
        .err()
        .ok_or("indicator")?;
    assert_eq!(
        (error.kind, error.rule),
        (ApiErrorKind::InvalidArgument, "bcbFocus.R1")
    );
    let relative = ClientOptions {
        base_url: Some("/relative".to_owned()),
        ..ClientOptions::default()
    };
    assert!(bcb_focus::get_expectations_with("IPCA", relative.clone()).is_err());
    assert!(bcb_ptax::get_rate_with("USD", "2024-03-15", relative.clone()).is_err());
    assert!(
        brasil_interface_apis::transferegov::list_action_plans_with(
            &brasil_interface_apis::transferegov::ActionPlanQuery::default(),
            relative
        )
        .is_err()
    );
    let city = "x".repeat(257);
    let error = cep::get_info_by_address_with("SP", &city, "Paulista", at(address))
        .err()
        .ok_or("city")?;
    assert_eq!(
        (error.kind, error.rule),
        (ApiErrorKind::InvalidInput, "cep.R13")
    );
    assert!(
        lines.try_recv().is_err(),
        "a value over the cap reached the network"
    );
    Ok(())
}

/// The command line refuses a zero timeout itself, so the shared cases do not reach the library's own check.
#[test]
fn a_zero_timeout_is_refused_before_the_arguments() {
    let zero = || ClientOptions {
        timeout: Some(Duration::ZERO),
        ..ClientOptions::default()
    };
    let query = bndes::BndesDatasetSearchQuery {
        query: String::new(),
        page: None,
    };
    let aneel_query = aneel::AneelDatasetSearchQuery {
        query: String::new(),
        page: None,
    };
    let errors = [
        aneel::list_tariff_flags_with(0, zero()).err(),
        aneel::search_datasets_with(&aneel_query, zero()).err(),
        bndes::search_datasets_with(&query, zero()).err(),
        bndes::get_dataset_with("", zero()).err(),
        ipeadata::get_metadata_with("", zero()).err(),
        ipeadata::get_values_with("", zero()).err(),
        tcu::list_rulings_with(-1, 1, zero()).err(),
        tcu::list_debarred_companies_with(zero()).err(),
    ];
    for error in errors {
        assert_eq!(error.map(|e| e.rule), Some("C-NET-2"));
    }
}

#[test]
fn ipeadata_values_rejects_bad_envelope() -> TestResult {
    let (address, _lines) = fake("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}")?;
    let error = ipeadata::get_values_with("S", at(address))
        .err()
        .ok_or("values")?;
    assert_eq!(error.kind, ApiErrorKind::Upstream);
    Ok(())
}

#[test]
fn tcu_post_transport_and_bad_replies() -> TestResult {
    let closed = TcpListener::bind("127.0.0.1:0")?;
    let port = closed.local_addr()?.port();
    drop(closed);
    let options = ClientOptions {
        base_url: Some(format!("http://127.0.0.1:{port}")),
        ..ClientOptions::default()
    };
    assert_eq!(
        tcu::list_debarred_companies_with(options).unwrap_err().kind,
        ApiErrorKind::Network
    );

    let (address, _) = fake("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}")?;
    assert_eq!(
        tcu::list_rulings_with(0, 1, at(address)).unwrap_err().kind,
        ApiErrorKind::Upstream
    );

    for body in [
        "{}",
        r#"[{"tipoRegistro":"CNPJ"}]"#,
        r#"[{"tipoRegistro":"CNPJ","numeroProcessoFormatado":"1","nome":"X","numeroRegistro":1}]"#,
    ] {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let addr = listener.local_addr()?;
        let reply = format!(
            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        let handle = thread::spawn(move || {
            use std::io::Read;
            let (mut sock, _) = listener.accept().unwrap();
            let mut buf = [0u8; 1024];
            let _ = sock.read(&mut buf);
            sock.write_all(reply.as_bytes()).unwrap();
        });
        assert_eq!(
            tcu::list_debarred_companies_with(at(addr))
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
        handle.join().unwrap();
    }
    Ok(())
}

#[test]
fn a_404_from_the_tcu_post_names_its_rule() -> TestResult {
    let (address, _) = fake("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n")?;
    let error = tcu::list_debarred_companies_with(at(address))
        .err()
        .ok_or("a 404 is an error")?;
    assert_eq!((error.kind, error.rule), (ApiErrorKind::NotFound, "tcu.R8"));
    Ok(())
}

#[test]
fn siconfi_percent_encodes_only_what_rfc_3986_reserves() -> TestResult {
    let (address, lines) =
        fake("HTTP/1.1 200 OK\r\nContent-Length: 28\r\n\r\n{\"items\":[],\"hasMore\":false}")?;
    let query = siconfi::DcaQuery {
        year: 2023,
        entity_code: 1,
        annex: Some("DCA-Anexo I.A_~ç&".to_owned()),
    };
    siconfi::get_dca_with(&query, at(address))?;
    let line = lines.recv_timeout(Duration::from_secs(5))?;
    assert!(
        line.contains("&no_anexo=DCA-Anexo%20I.A_~%C3%A7%26 "),
        "{line}"
    );
    Ok(())
}

#[test]
fn a_transferegov_page_of_exactly_100_rows_is_the_last() -> TestResult {
    let row = r#"{"id_plano_acao":1,"codigo_plano_acao":"c","ano_plano_acao":2024,"modalidade_plano_acao":"Especial","situacao_plano_acao":"CIENTE","cnpj_beneficiario_plano_acao":"11222333000181","nome_beneficiario_plano_acao":"N","uf_beneficiario_plano_acao":"MG","nome_parlamentar_emenda_plano_acao":"P","ano_emenda_parlamentar_plano_acao":"2024","codigo_parlamentar_emenda_plano_acao":"1","sequencial_emenda_parlamentar_plano_acao":1,"numero_emenda_parlamentar_plano_acao":"1","codigo_emenda_parlamentar_formatado_plano_acao":"1","codigo_descricao_areas_politicas_publicas_plano_acao":null,"descricao_programacao_orcamentaria_plano_acao":null,"motivo_impedimento_plano_acao":null,"valor_custeio_plano_acao":0,"valor_investimento_plano_acao":0,"id_programa":1}"#;
    for (count, has_more) in [(100, false), (101, true)] {
        let body = format!("[{}]", vec![row; count].join(","));
        let (address, _lines) = fake(format!(
            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        ))?;
        let query = brasil_interface_apis::transferegov::ActionPlanQuery::default();
        let page =
            brasil_interface_apis::transferegov::list_action_plans_with(&query, at(address))?;
        assert_eq!((page.items.len(), page.has_more), (100, has_more));
    }
    Ok(())
}
