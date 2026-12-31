//! End-to-end CLI smoke test for `brasili pncp`.

use std::error::Error;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::process::Command;

type TestResult = Result<(), Box<dyn Error>>;

fn serve_once(status: &str, body: &str) -> Result<String, Box<dyn Error>> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let addr = listener.local_addr()?;
    let status = status.to_owned();
    let body = body.to_owned();
    std::thread::spawn(move || {
        if let Ok((mut stream, _)) = listener.accept() {
            let mut buf = [0u8; 1024];
            let _ = stream.read(&mut buf);
            let resp = format!(
                "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            let _ = stream.write_all(resp.as_bytes());
        }
    });
    Ok(format!("http://{addr}"))
}

#[test]
fn pncp_list_tenders_and_get_organ_via_cli() -> TestResult {
    let body = r#"{"data":[{"numeroControlePNCP":"1","numeroCompra":"PE1","anoCompra":2026,"processo":"P1","orgaoEntidade":{"cnpj":"11222333000181","razaoSocial":"ORG"},"unidadeOrgao":{"nomeUnidade":"U","municipioNome":"M","ufSigla":"SP"},"modalidadeId":6,"modalidadeNome":"Pregao","situacaoCompraNome":"OK","objetoCompra":"Obj","valorTotalEstimado":10.5,"dataPublicacaoPncp":"2026-12-01T00:00:00"}],"paginasRestantes":0}"#;
    let base = serve_once("200 OK", body)?;
    let out = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args([
            "pncp",
            "list-tenders",
            r#"{"startDate":"2026-12-01","endDate":"2026-12-02","modality":6}"#,
            "--base-url",
            &base,
        ])
        .output()?;
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );

    let organ_body =
        r#"{"cnpj":"11222333000181","razaoSocial":"ORG","statusAtivo":true,"validado":false}"#;
    let base2 = serve_once("200 OK", organ_body)?;
    let out2 = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["pncp", "get-organ", "11222333000181", "--base-url", &base2])
        .output()?;
    assert!(
        out2.status.success(),
        "{}",
        String::from_utf8_lossy(&out2.stderr)
    );
    let out3 = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["pncp", "nope"])
        .output()?;
    assert!(!out3.status.success());

    for bad_query in [
        r#"{"endDate":"2026-12-02","modality":6}"#,
        r#"{"startDate":"2026-12-01","modality":6}"#,
        r#"{"startDate":"2026-12-01","endDate":"2026-12-02"}"#,
        r#"{"startDate":"2026-12-01","endDate":"2026-12-02","modality":6,"page":"x"}"#,
    ] {
        let out_bad = Command::new(env!("CARGO_BIN_EXE_brasili"))
            .args(["pncp", "list-tenders", bad_query])
            .output()?;
        assert!(!out_bad.status.success());
    }

    let options = serde_json::Map::new();
    let args = [serde_json::json!("bad")];
    let err = brasili::call::run(&brasili::call::Request {
        id: "pncp.listTenders",
        args: &args,
        options: &options,
    })
    .unwrap_err();
    match err {
        brasili::call::Failure::Request { field, rule, .. } => {
            assert_eq!(field.as_deref(), Some("query"));
            assert_eq!(rule, "pncp.R2");
        }
        other => panic!("unexpected error: {other:?}"),
    }
    Ok(())
}
