use super::*;

#[test]
fn query_and_cnpj_validation() {
    let q = TenderQuery {
        start_date: "2026-12-01".into(),
        end_date: "2026-12-02".into(),
        modality: 6,
        page: None,
    };
    assert_eq!(
        parse_query(&q).unwrap(),
        ("20261201".into(), "20261202".into(), 6, 1)
    );
    assert_eq!(cnpj_of(" 11.222.333/0001-81 ").unwrap(), "11222333000181");
    assert_eq!(cnpj_of("12.abc.345/01de-35").unwrap(), "12ABC34501DE35");
    assert!(cnpj_of(&"1".repeat(257)).is_err());
    assert!(cnpj_of("123").is_err());
    assert!(cnpj_of("12ébc34501de35").is_err());
    assert!(cnpj_of("000000000000AA").is_err());
    let bad_date = TenderQuery {
        start_date: "2026-02-30".into(),
        ..q.clone()
    };
    assert_eq!(
        parse_query(&bad_date).unwrap_err().kind,
        ApiErrorKind::InvalidInput
    );
    let bad_end = TenderQuery {
        end_date: "2026-02-30".into(),
        ..q.clone()
    };
    assert_eq!(
        parse_query(&bad_end).unwrap_err().kind,
        ApiErrorKind::InvalidInput
    );
    let inverted = TenderQuery {
        start_date: "2026-12-05".into(),
        ..q.clone()
    };
    assert_eq!(
        parse_query(&inverted).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    let bad_mod = TenderQuery {
        modality: 0,
        ..q.clone()
    };
    assert!(parse_query(&bad_mod).is_err());
    let bad_page = TenderQuery { page: Some(0), ..q };
    assert!(parse_query(&bad_page).is_err());
}

#[test]
fn whole_and_has_more_validation() {
    let ok = RawValue::from_string("42".into()).unwrap();
    assert_eq!(whole_of(LIST_FN, &ok).unwrap(), 42);
    let neg = RawValue::from_string("-1".into()).unwrap();
    assert!(whole_of(LIST_FN, &neg).is_err());
    let big = RawValue::from_string("9007199254740993".into()).unwrap();
    assert!(whole_of(LIST_FN, &big).is_err());
    let huge = RawValue::from_string("999999999999999999999999".into()).unwrap();
    assert!(whole_of(LIST_FN, &huge).is_err());
    let wire = TenderPageWire {
        data: Vec::new(),
        remaining: None,
        page_number: Some(RawValue::from_string("1".into()).unwrap()),
        total_pages: Some(RawValue::from_string("2".into()).unwrap()),
    };
    assert!(has_more_of(&wire).unwrap());
    let missing = TenderPageWire {
        data: Vec::new(),
        remaining: None,
        page_number: None,
        total_pages: None,
    };
    assert!(has_more_of(&missing).is_err());
    let bad_rem = TenderPageWire {
        data: Vec::new(),
        remaining: Some(RawValue::from_string("-1".into()).unwrap()),
        page_number: None,
        total_pages: None,
    };
    assert!(has_more_of(&bad_rem).is_err());
    let bad_page = TenderPageWire {
        data: Vec::new(),
        remaining: None,
        page_number: Some(RawValue::from_string("-1".into()).unwrap()),
        total_pages: Some(RawValue::from_string("2".into()).unwrap()),
    };
    assert!(has_more_of(&bad_page).is_err());
    let bad_total = TenderPageWire {
        data: Vec::new(),
        remaining: None,
        page_number: Some(RawValue::from_string("1".into()).unwrap()),
        total_pages: Some(RawValue::from_string("-1".into()).unwrap()),
    };
    assert!(has_more_of(&bad_total).is_err());
}

fn serve_once(status: &str, body: &str) -> String {
    use std::io::{Read, Write};
    use std::net::TcpListener;
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let status = status.to_owned();
    let body = body.to_owned();
    std::thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let mut buf = [0u8; 1024];
        let _ = stream.read(&mut buf);
        let resp = format!(
            "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        let _ = stream.write_all(resp.as_bytes());
    });
    format!("http://{addr}")
}

#[test]
fn http_client_paths_work_end_to_end() {
    let q = TenderQuery {
        start_date: "2026-12-01".into(),
        end_date: "2026-12-02".into(),
        modality: 6,
        page: None,
    };
    let opts = |url| ClientOptions {
        base_url: Some(url),
        ..ClientOptions::default()
    };
    let page204 = list_tenders_with(&q, opts(serve_once("204 No Content", ""))).unwrap();
    assert!(!page204.has_more && page204.items.is_empty());

    let err404 = list_tenders_with(&q, opts(serve_once("404 Not Found", "{}"))).unwrap_err();
    assert_eq!(err404.kind, ApiErrorKind::NotFound);

    let body = r#"{"data":[{"numeroControlePNCP":"1","numeroCompra":"PE1","anoCompra":2026,"processo":"P1","orgaoEntidade":{"cnpj":"11222333000181","razaoSocial":"ORG"},"unidadeOrgao":{"nomeUnidade":"U","municipioNome":"M","ufSigla":"SP"},"modalidadeId":6,"modalidadeNome":"Pregao","situacaoCompraNome":"OK","objetoCompra":"Obj","valorTotalEstimado":10.5,"dataPublicacaoPncp":"2026-12-01T00:00:00"},{"numeroControlePNCP":"2","numeroCompra":"PE2","anoCompra":2026,"orgaoEntidade":{"cnpj":"11222333000181","razaoSocial":"ORG"},"unidadeOrgao":{"nomeUnidade":"U","municipioNome":"M","ufSigla":"SP"},"modalidadeId":6,"modalidadeNome":"Pregao","situacaoCompraNome":"OK","objetoCompra":"Obj","dataPublicacaoPncp":"2026-12-01T00:00:00"}],"paginasRestantes":1}"#;
    let page200 = list_tenders_with(&q, opts(serve_once("200 OK", body))).unwrap();
    assert!(page200.has_more);
    assert_eq!(page200.items.len(), 2);
    assert_eq!(page200.items[0].estimated_total.as_deref(), Some("10.5"));
    assert!(page200.items[1].estimated_total.is_none());

    assert!(
        get_organ_with("11444777000161", opts(serve_once("404 Not Found", "{}")))
            .unwrap()
            .is_none()
    );
    let organ_body =
        r#"{"cnpj":"11222333000181","razaoSocial":"ORG","statusAtivo":true,"validado":false}"#;
    let organ = get_organ_with("11222333000181", opts(serve_once("200 OK", organ_body)))
        .unwrap()
        .unwrap();
    assert!(organ.active && !organ.validated);

    assert_eq!(
        list_tenders_with(
            &q,
            ClientOptions {
                base_url: Some("bad".into()),
                ..ClientOptions::default()
            }
        )
        .unwrap_err()
        .kind,
        ApiErrorKind::InvalidArgument
    );
    assert!(
        list_tenders_with(
            &TenderQuery {
                modality: 0,
                ..q.clone()
            },
            opts("http://127.0.0.1:1".into())
        )
        .is_err()
    );
    assert!(list_tenders_with(&q, opts(serve_once("200 OK", "not-json"))).is_err());
    assert!(list_tenders_with(&q, opts(serve_once("200 OK", r#"{"data":[]}"#))).is_err());
    let bad_year = body.replace("2026,\"processo\"", "\"x\",\"processo\"");
    assert!(list_tenders_with(&q, opts(serve_once("200 OK", &bad_year))).is_err());
    let bad_mod = body.replace("\"modalidadeId\":6", "\"modalidadeId\":\"x\"");
    assert!(list_tenders_with(&q, opts(serve_once("200 OK", &bad_mod))).is_err());
    let bad_est = body.replace("10.5", "1e5");
    assert!(list_tenders_with(&q, opts(serve_once("200 OK", &bad_est))).is_err());
    assert!(
        get_organ_with(
            "11222333000181",
            ClientOptions {
                base_url: Some("bad".into()),
                ..ClientOptions::default()
            }
        )
        .is_err()
    );
    assert!(get_organ_with("123", ClientOptions::default()).is_err());
    assert!(get_organ_with("11222333000181", opts(serve_once("200 OK", "not-json"))).is_err());
    assert_eq!(
        get_organ_with("00000000000000", opts(serve_once("400 Bad Request", "{}")))
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidInput
    );
    assert!(list_tenders_with(&q, opts(serve_once("400 Bad Request", "{}"))).is_err());
    assert!(
        list_tenders_with(
            &q,
            opts(serve_once(
                "200 OK",
                r#"{"data":["x"],"paginasRestantes":0}"#
            ))
        )
        .is_err()
    );
    assert!(list_tenders(&TenderQuery { modality: 0, ..q }).is_err());
    assert!(get_organ("123").is_err());
}
