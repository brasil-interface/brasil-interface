//! Unit tests for the SICONFI client.

#![expect(
    clippy::expect_used,
    reason = "integration tests fail fast on unexpected setup/response errors"
)]

use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;

use brasil_interface_apis::siconfi::{
    DcaEntry, DcaQuery, Periodicity, RgfEntry, RgfQuery, RreoEntry, RreoQuery, StatementType,
    get_dca, get_dca_with, get_rgf, get_rgf_with, get_rreo, get_rreo_with, list_entities,
    list_entities_with,
};
use brasil_interface_apis::{ApiErrorKind, ClientOptions};

fn serve_many(bodies: Vec<(u16, String)>) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
    let addr = listener.local_addr().expect("addr");
    thread::spawn(move || {
        for (status, body) in bodies {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buf = [0u8; 4096];
                let _ = stream.read(&mut buf);
                let resp = format!(
                    "HTTP/1.1 {status} OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        }
    });
    format!("http://{addr}")
}

fn opts(url: &str) -> ClientOptions {
    ClientOptions {
        base_url: Some(url.to_owned()),
        ..ClientOptions::default()
    }
}

const fn rreo_q(year: i64, period: i64, entity_code: i64) -> RreoQuery {
    RreoQuery {
        year,
        period,
        entity_code,
        statement_type: None,
        annex: None,
    }
}

fn rgf_q(year: i64, period: i64, entity_code: i64, power: &str) -> RgfQuery {
    RgfQuery {
        year,
        period,
        entity_code,
        power: power.to_owned(),
        periodicity: None,
        statement_type: None,
        annex: None,
    }
}

const fn dca_q(year: i64, entity_code: i64) -> DcaQuery {
    DcaQuery {
        year,
        entity_code,
        annex: None,
    }
}

#[test]
fn validation_and_option_errors() {
    let mut long_annex = rreo_q(2024, 1, 35);
    long_annex.annex = Some("a".repeat(257));
    let err = get_rreo(&long_annex).expect_err("over cap");
    assert_eq!(
        (err.kind, err.rule),
        (ApiErrorKind::InvalidArgument, "siconfi.R7")
    );
    let mut empty_annex = rreo_q(2024, 1, 35);
    empty_annex.annex = Some("   ".to_owned());
    assert_eq!(
        get_rreo(&empty_annex).expect_err("empty").rule,
        "siconfi.R7"
    );
    assert_eq!(
        get_rreo(&rreo_q(0, 1, 35)).expect_err("bad year").rule,
        "siconfi.R4"
    );
    assert_eq!(
        get_rreo(&rreo_q(2024, 0, 35)).expect_err("bad period").rule,
        "siconfi.R4"
    );
    assert_eq!(
        get_rreo(&rreo_q(2024, 1, 0)).expect_err("bad ent").rule,
        "siconfi.R4"
    );
    assert_eq!(
        get_rgf(&rgf_q(2024, 1, 35, &"E".repeat(257)))
            .expect_err("long")
            .rule,
        "siconfi.R5"
    );
    assert_eq!(
        get_rgf(&rgf_q(2024, 1, 35, "EE"))
            .expect_err("bad power")
            .rule,
        "siconfi.R5"
    );
    assert_eq!(
        get_rgf(&rgf_q(0, 1, 35, "E")).expect_err("rgf year").rule,
        "siconfi.R5"
    );
    assert_eq!(
        get_rgf(&rgf_q(2024, 1, 0, "E")).expect_err("rgf ent").rule,
        "siconfi.R5"
    );
    let mut sem = rgf_q(2024, 3, 35, "E");
    sem.periodicity = Some(Periodicity::Semestral);
    assert_eq!(get_rgf(&sem).expect_err("sem").rule, "siconfi.R5");
    let mut bad_rgf_annex = rgf_q(2024, 1, 35, "E");
    bad_rgf_annex.annex = Some(" ".to_owned());
    assert_eq!(get_rgf(&bad_rgf_annex).expect_err("a").rule, "siconfi.R7");
    assert_eq!(
        get_dca(&dca_q(0, 35)).expect_err("dca year").rule,
        "siconfi.R6"
    );
    assert_eq!(
        get_dca(&dca_q(2023, 0)).expect_err("dca ent").rule,
        "siconfi.R6"
    );
    let mut bad_dca_annex = dca_q(2023, 35);
    bad_dca_annex.annex = Some(" ".to_owned());
    assert_eq!(get_dca(&bad_dca_annex).expect_err("da").rule, "siconfi.R7");
}

#[test]
fn invalid_client_options_fail_before_request() {
    let bad = ClientOptions {
        base_url: Some("ftp://bad".to_owned()),
        ..ClientOptions::default()
    };
    assert_eq!(
        list_entities_with(bad.clone()).expect_err("ent").rule,
        "C-NET-2"
    );
    assert_eq!(
        get_rreo_with(&rreo_q(2024, 1, 35), bad.clone())
            .expect_err("r")
            .rule,
        "C-NET-2"
    );
    assert_eq!(
        get_rgf_with(&rgf_q(2024, 1, 35, "E"), bad.clone())
            .expect_err("g")
            .rule,
        "C-NET-2"
    );
    assert_eq!(
        get_dca_with(&dca_q(2023, 35), bad).expect_err("d").rule,
        "C-NET-2"
    );
}

#[test]
fn pagination_and_capital_errors() {
    let url = serve_many(vec![
        (200, "[]".to_owned()),
        (200, r#"{"items":[],"hasMore":true}"#.to_owned()),
        (200, r#"{"items":[{"cod_ibge":1,"ente":"U","capital":"9","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"cod_ibge":1,"ente":"U","capital":"0  ","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":true}"#.to_owned()),
        (200, r#"{"items":[{"cod_ibge":3550308,"ente":"SP","capital":"1  ","regiao":"SE","uf":"SP","esfera":"M","exercicio":2024,"populacao":2,"cnpj":"46395000000139"}],"hasMore":false}"#.to_owned()),
    ]);
    assert_eq!(
        list_entities_with(opts(&url)).expect_err("non-obj").rule,
        "siconfi.R2"
    );
    assert_eq!(
        list_entities_with(opts(&url)).expect_err("empty").rule,
        "siconfi.R2"
    );
    assert_eq!(
        list_entities_with(opts(&url)).expect_err("bad cap").rule,
        "siconfi.R3"
    );
    assert_eq!(list_entities_with(opts(&url)).expect("paged").len(), 2);

    let loop_url = serve_many(vec![
        (200, r#"{"items":[{}],"hasMore":true}"#.to_owned());
        20
    ]);
    assert_eq!(
        list_entities_with(opts(&loop_url)).expect_err("loop").rule,
        "siconfi.R2"
    );
}

#[test]
fn report_options_and_defaults() {
    let ok_url = serve_many(vec![
        (200, r#"{"items":[{"exercicio":2024,"demonstrativo":"RREO Simplificado","periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP","populacao":1,"anexo":"RREO-Anexo 01","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":10}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"S","instituicao":"C","cod_ibge":4305371,"uf":"RS","co_poder":"E","populacao":1,"anexo":"RGF-Anexo 01","esfera":"M","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":-1.5}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35,"uf":"SP","anexo":"DCA-Anexo I-AB","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":0,"populacao":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[],"hasMore":false}"#.to_owned()),
    ]);
    let mut rreo_in = rreo_q(2024, 1, 35);
    rreo_in.statement_type = Some(StatementType::Simplified);
    rreo_in.annex = Some("RREO-Anexo 01".to_owned());
    assert_eq!(
        get_rreo_with(&rreo_in, opts(&ok_url)).expect("rreo").len(),
        1
    );
    let mut rgf_in = rgf_q(2024, 1, 4_305_371, "e");
    rgf_in.periodicity = Some(Periodicity::Semestral);
    rgf_in.statement_type = Some(StatementType::Simplified);
    rgf_in.annex = Some("RGF-Anexo 01".to_owned());
    assert_eq!(get_rgf_with(&rgf_in, opts(&ok_url)).expect("rgf").len(), 1);
    let mut dca_in = dca_q(2023, 35);
    dca_in.annex = Some("DCA-Anexo I-AB!".to_owned());
    assert_eq!(get_dca_with(&dca_in, opts(&ok_url)).expect("dca").len(), 1);
    for pw in ["L", "J", "M", "D"] {
        assert_eq!(
            get_rgf_with(&rgf_q(2024, 1, 35, pw), opts(&ok_url)).expect("pw"),
            [] as [RgfEntry; 0]
        );
    }
    assert_eq!(
        get_rreo_with(&rreo_q(2024, 1, 35), opts(&ok_url)).expect("r"),
        [] as [RreoEntry; 0]
    );
    assert_eq!(
        get_dca_with(&dca_q(2023, 35), opts(&ok_url)).expect("d"),
        [] as [DcaEntry; 0]
    );
    let _ = std::hint::black_box(list_entities as fn() -> _);
}

#[test]
fn row_decode_error_regions_are_all_upstream() {
    let bodies: Vec<(u16, String)> = vec![
        (200, r#"{"items":[{}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"cod_ibge":"x","ente":"U","capital":"0","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"0"}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"cod_ibge":1,"ente":"U","capital":"0","regiao":"BR","uf":1,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"0"}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"cod_ibge":1,"ente":"U","capital":"0","regiao":"BR","uf":null,"esfera":"U","exercicio":"x","populacao":1,"cnpj":"0"}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"cod_ibge":1,"ente":"U","capital":"0","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":"x","cnpj":"0"}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":"x","demonstrativo":"RREO","periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"demonstrativo":"RREO","periodo":"x","periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"demonstrativo":"RREO","periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":"x","uf":"SP","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"demonstrativo":"RREO","periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP","populacao":"x","anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"demonstrativo":"RREO","periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":"x"}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":"x","periodo":1,"periodicidade":"Q","instituicao":"C","cod_ibge":35,"uf":"SP","co_poder":"E","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"periodo":"x","periodicidade":"Q","instituicao":"C","cod_ibge":35,"uf":"SP","co_poder":"E","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"Q","instituicao":"C","cod_ibge":"x","uf":"SP","co_poder":"E","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"Q","instituicao":"C","cod_ibge":35,"uf":"SP","co_poder":"E","populacao":"x","anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"Q","instituicao":"C","cod_ibge":35,"uf":"SP","co_poder":"E","populacao":1,"anexo":"A","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":"x"}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":"x","instituicao":"SP","cod_ibge":35,"uf":"SP","anexo":"A","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1,"populacao":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":"x","uf":"SP","anexo":"A","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1,"populacao":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35,"uf":"SP","anexo":"A","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":"x","populacao":1}],"hasMore":false}"#.to_owned()),
        (200, r#"{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35,"uf":"SP","anexo":"A","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":1,"populacao":"x"}],"hasMore":false}"#.to_owned()),
    ];
    let url = serve_many(bodies);
    for _ in 0..5 {
        assert_eq!(
            list_entities_with(opts(&url)).expect_err("ent").kind,
            ApiErrorKind::Upstream
        );
    }
    for _ in 0..6 {
        assert_eq!(
            get_rreo_with(&rreo_q(2024, 1, 35), opts(&url))
                .expect_err("rreo")
                .kind,
            ApiErrorKind::Upstream
        );
    }
    for _ in 0..6 {
        assert_eq!(
            get_rgf_with(&rgf_q(2024, 1, 35, "E"), opts(&url))
                .expect_err("rgf")
                .kind,
            ApiErrorKind::Upstream
        );
    }
    for _ in 0..5 {
        assert_eq!(
            get_dca_with(&dca_q(2023, 35), opts(&url))
                .expect_err("dca")
                .kind,
            ApiErrorKind::Upstream
        );
    }
    let net_err = serve_many(vec![(500, "{}".to_owned()); 3]);
    assert_eq!(
        get_rreo_with(&rreo_q(2024, 1, 35), opts(&net_err))
            .expect_err("r500")
            .kind,
        ApiErrorKind::Upstream
    );
    assert_eq!(
        get_rgf_with(&rgf_q(2024, 1, 35, "E"), opts(&net_err))
            .expect_err("g500")
            .kind,
        ApiErrorKind::Upstream
    );
    assert_eq!(
        get_dca_with(&dca_q(2023, 35), opts(&net_err))
            .expect_err("d500")
            .kind,
        ApiErrorKind::Upstream
    );
}
