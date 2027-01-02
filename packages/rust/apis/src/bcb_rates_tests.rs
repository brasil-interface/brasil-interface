use serde_json::{Value, json};

use super::*;

fn serve(status: &str, body: String) -> ClientOptions {
    use std::io::{BufRead, BufReader, Write};
    use std::net::TcpListener;
    use std::thread;

    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let status = status.to_owned();
    thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let mut reader = BufReader::new(&stream);
        let mut line = String::new();
        let _ = reader.read_line(&mut line);
        while reader.read_line(&mut line).is_ok_and(|n| n > 2) {
            line.clear();
        }
        let resp = format!(
            "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        );
        let _ = stream.write_all(resp.as_bytes());
    });
    ClientOptions {
        base_url: Some(format!("http://{addr}")),
        ..ClientOptions::default()
    }
}

fn bad_opts() -> ClientOptions {
    ClientOptions {
        base_url: Some("ftp://bad".to_owned()),
        ..ClientOptions::default()
    }
}

#[test]
fn validates_query_fields() {
    assert_eq!(
        check_text(FN_HOME, "yearMonth", "bcbRates.R1", " 2026-10 ").unwrap(),
        "2026-10"
    );
    assert!(is_year_month("2026-01"));
    assert!(!is_year_month("2026-13"));
    assert!(!is_year_month("bad"));
    let long = "x".repeat(257);
    assert_eq!(
        check_text(FN_HOME, "yearMonth", "bcbRates.R1", &long)
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        check_text(FN_HOME, "yearMonth", "bcbRates.R1", "   ")
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(check_page(FN_HOME, None).unwrap(), 1);
    assert_eq!(
        check_page(FN_HOME, Some(0)).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        check_page(FN_HOME, Some(10_000_001)).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(literal_of("Banco's Test"), "Banco%27%27s%20Test");
    assert_eq!(literal_of("A-._~"), "A-._~");
}

#[test]
fn lists_home_loan_rates_and_errors() {
    let rows: Vec<Value> = (1..=101)
        .map(|i| json!({"Mes":"Out-2026","Modalidade":"M","Posicao":i,"InstituicaoFinanceira":"B","TaxaJurosAoMes":0.95,"TaxaJurosAoAno":12.0,"cnpj8":"00000001","anoMes":"2026-10"}))
        .collect();
    let q = HomeLoanRatesQuery {
        year_month: "2026-10".to_owned(),
        modality: Some("Banco's".to_owned()),
        page: Some(2),
    };
    let page =
        list_home_loan_rates_with(&q, serve("200 OK", json!({"value": rows}).to_string())).unwrap();
    assert!(page.has_more);
    assert_eq!(page.items.len(), 100);
    let full = json!({"value": rows[..100]}).to_string();
    let page = list_home_loan_rates_with(&q, serve("200 OK", full)).unwrap();
    assert!(!page.has_more);
    assert_eq!(page.items.len(), 100);
    assert!(list_home_loan_rates_with(&q, bad_opts()).is_err());
    assert!(
        list_home_loan_rates(&HomeLoanRatesQuery {
            year_month: "   ".to_owned(),
            modality: None,
            page: None,
        })
        .is_err()
    );
    assert!(
        list_home_loan_rates(&HomeLoanRatesQuery {
            year_month: "2026-13".to_owned(),
            modality: None,
            page: None,
        })
        .is_err()
    );
    assert!(
        list_home_loan_rates(&HomeLoanRatesQuery {
            year_month: "2026-10".to_owned(),
            modality: Some("   ".to_owned()),
            page: None,
        })
        .is_err()
    );
    assert!(
        list_home_loan_rates(&HomeLoanRatesQuery {
            year_month: "2026-10".to_owned(),
            modality: None,
            page: Some(0),
        })
        .is_err()
    );
    let empty = list_home_loan_rates_with(
        &HomeLoanRatesQuery {
            year_month: "2026-01".to_owned(),
            modality: None,
            page: None,
        },
        serve("200 OK", json!({"value": []}).to_string()),
    )
    .unwrap();
    assert!(!empty.has_more);
    assert_eq!(empty.items, []);
    assert_eq!(
        list_home_loan_rates_with(&q, serve("404 Not Found", "{}".to_owned()))
            .unwrap_err()
            .kind,
        ApiErrorKind::NotFound
    );
    assert_eq!(
        list_home_loan_rates_with(&q, serve("200 OK", "bad".to_owned()))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
    for (pos, month_rate, year_rate) in [
        (json!(-1), json!(0.95), json!(12.0)),
        (json!(1), json!("bad"), json!(12.0)),
        (json!(1), json!(0.95), json!("bad")),
    ] {
        let body = json!({"value":[{"Mes":"Out-2026","Modalidade":"M","Posicao":pos,"InstituicaoFinanceira":"B","TaxaJurosAoMes":month_rate,"TaxaJurosAoAno":year_rate,"cnpj8":"00000001","anoMes":"2026-10"}]}).to_string();
        assert_eq!(
            list_home_loan_rates_with(&q, serve("200 OK", body))
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
    }
}

#[test]
fn lists_daily_rates_and_errors() {
    let rows: Vec<Value> = (1..=101)
        .map(|i| json!({"InicioPeriodo":"2026-12-01","FimPeriodo":"2026-12-07","Segmento":"PESSOA FÍSICA","Modalidade":"Cheque","Posicao":i,"InstituicaoFinanceira":"B","TaxaJurosAoMes":2.5,"TaxaJurosAoAno":34.49,"cnpj8":"00000001"}))
        .collect();
    let q = DailyRatesQuery {
        start_date: "2026-12-01".to_owned(),
        segment: Some("PESSOA FÍSICA".to_owned()),
        modality: Some("Cheque".to_owned()),
        page: Some(1),
    };
    let page =
        list_daily_rates_with(&q, serve("200 OK", json!({"value": rows}).to_string())).unwrap();
    assert!(page.has_more);
    assert_eq!(page.items.len(), 100);
    let full = json!({"value": rows[..100]}).to_string();
    let page = list_daily_rates_with(&q, serve("200 OK", full)).unwrap();
    assert!(!page.has_more);
    assert_eq!(page.items.len(), 100);
    assert!(list_daily_rates_with(&q, bad_opts()).is_err());
    for bad_q in [
        DailyRatesQuery {
            start_date: "   ".to_owned(),
            segment: None,
            modality: None,
            page: None,
        },
        DailyRatesQuery {
            start_date: "2026-02-30".to_owned(),
            segment: None,
            modality: None,
            page: None,
        },
        DailyRatesQuery {
            start_date: "2026-12-01".to_owned(),
            segment: Some("   ".to_owned()),
            modality: None,
            page: None,
        },
        DailyRatesQuery {
            start_date: "2026-12-01".to_owned(),
            segment: None,
            modality: Some("   ".to_owned()),
            page: None,
        },
        DailyRatesQuery {
            start_date: "2026-12-01".to_owned(),
            segment: None,
            modality: None,
            page: Some(0),
        },
    ] {
        assert_eq!(
            list_daily_rates(&bad_q).unwrap_err().kind,
            ApiErrorKind::InvalidArgument
        );
    }
    let empty = list_daily_rates_with(
        &DailyRatesQuery {
            start_date: "2026-12-01".to_owned(),
            segment: None,
            modality: None,
            page: None,
        },
        serve("200 OK", json!({"value": []}).to_string()),
    )
    .unwrap();
    assert!(!empty.has_more);
    assert_eq!(empty.items, []);
    assert_eq!(
        list_daily_rates_with(&q, serve("404 Not Found", "{}".to_owned()))
            .unwrap_err()
            .kind,
        ApiErrorKind::NotFound
    );
    assert_eq!(
        list_daily_rates_with(&q, serve("200 OK", "bad".to_owned()))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
    for (pos, month_rate, year_rate) in [
        (json!(-1), json!(1.0), json!(12.0)),
        (json!(1), json!("bad"), json!(12.0)),
        (json!(1), json!(1.0), json!("bad")),
    ] {
        let body = json!({"value":[{"InicioPeriodo":"2026-12-01","FimPeriodo":"2026-12-07","Segmento":"PF","Modalidade":"M","Posicao":pos,"InstituicaoFinanceira":"B","TaxaJurosAoMes":month_rate,"TaxaJurosAoAno":year_rate,"cnpj8":"00000001"}]}).to_string();
        assert_eq!(
            list_daily_rates_with(&q, serve("200 OK", body))
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
    }
}

#[test]
fn lists_daily_periods_and_errors() {
    let periods = list_daily_periods_with(serve(
        "200 OK",
        json!({"value":[{"inicioPeriodo":"2026-12-08","fimPeriodo":"2026-12-14"}]}).to_string(),
    ))
    .unwrap();
    assert_eq!(periods.len(), 1);
    assert_eq!(
        list_daily_periods_with(serve("404 Not Found", "{}".to_owned()))
            .unwrap_err()
            .kind,
        ApiErrorKind::NotFound
    );
    assert_eq!(
        list_daily_periods_with(serve("200 OK", "bad".to_owned()))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
    assert!(list_daily_periods_with(bad_opts()).is_err());
}
