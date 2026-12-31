use super::*;
use serde_json::json;

const GOOD_SENATOR: &str = r#"{"IdentificacaoParlamentar":{"CodigoParlamentar":"1","NomeParlamentar":"A","NomeCompletoParlamentar":"B","SexoParlamentar":"F","SiglaPartidoParlamentar":"PT","UfParlamentar":"SP","UrlFotoParlamentar":"https://x/p.jpg","UrlPaginaParlamentar":"https://x/p","EmailParlamentar":"a@b.br"}}"#;
const GOOD_MATTER: &str = r#"{"id":8542078,"codigoMateria":160000,"identificacao":"PL 4507/2023","tramitando":"Sim","tipoDocumento":"Projeto de Lei Ordinária","ementa":"Ementa","autoria":"Sen","dataApresentacao":"2026-01-02","situacaoAtual":"ATIVA","urlDocumento":"https://x/doc"}"#;

fn client() -> Client {
    Client::new("senado.test", BASE_URL, ClientOptions::default()).unwrap()
}

fn bad_opts() -> ClientOptions {
    ClientOptions {
        base_url: Some("ftp://bad".to_owned()),
        ..ClientOptions::default()
    }
}

fn upstream<T: std::fmt::Debug>(res: Result<T, ApiError>) {
    assert_eq!(res.unwrap_err().kind, ApiErrorKind::Upstream);
}

#[test]
fn senator_rejects_every_bad_field_and_shape() {
    let c = client();
    let good: Value = serde_json::from_str(GOOD_SENATOR).unwrap();
    assert!(senator_of(&c, &good).is_ok());
    for bad in [
        json!([]),
        json!({}),
        json!({"IdentificacaoParlamentar": []}),
    ] {
        upstream(senator_of(&c, &bad));
    }
    for key in [
        "CodigoParlamentar",
        "NomeParlamentar",
        "NomeCompletoParlamentar",
        "SexoParlamentar",
        "SiglaPartidoParlamentar",
        "UfParlamentar",
        "UrlFotoParlamentar",
        "UrlPaginaParlamentar",
        "EmailParlamentar",
    ] {
        let mut v = good.clone();
        v["IdentificacaoParlamentar"][key] = json!(123);
        upstream(senator_of(&c, &v));
    }
}

#[test]
fn matter_rejects_every_bad_field_and_shape() {
    let c = client();
    let good: Value = serde_json::from_str(GOOD_MATTER).unwrap();
    assert!(matter_of(&c, &good).unwrap().in_progress);
    upstream(matter_of(&c, &json!([])));
    let mut bare: Value = serde_json::from_str(
        r#"{"id":8542078,"codigoMateria":160000,"identificacao":"PL 4507/2023","tramitando":"Não"}"#,
    )
    .unwrap();
    assert_eq!(matter_of(&c, &bare).unwrap().summary, None);
    bare["tramitando"] = json!("Talvez");
    upstream(matter_of(&c, &bare));
    for key in ["id", "codigoMateria"] {
        let mut v = good.clone();
        v[key] = json!("160000");
        upstream(matter_of(&c, &v));
        v[key] = json!(0);
        upstream(matter_of(&c, &v));
    }
    for key in ["identificacao", "tramitando"] {
        let mut v = good.clone();
        v[key] = json!(123);
        upstream(matter_of(&c, &v));
    }
    for key in [
        "tipoDocumento",
        "ementa",
        "autoria",
        "dataApresentacao",
        "situacaoAtual",
        "urlDocumento",
    ] {
        let mut v = good.clone();
        v[key] = json!(123);
        upstream(matter_of(&c, &v));
    }
    let mut bad_date = good;
    bad_date["dataApresentacao"] = json!("bad");
    upstream(matter_of(&c, &bad_date));
}

fn serve(status: u16, body: String) -> ClientOptions {
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::thread;

    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let mut buf = [0u8; 1024];
        let _ = stream.read(&mut buf);
        let resp = format!(
            "HTTP/1.1 {status} OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        let _ = stream.write_all(resp.as_bytes());
    });
    ClientOptions {
        base_url: Some(format!("http://{addr}")),
        ..ClientOptions::default()
    }
}

#[test]
fn endpoints_cover_options_errors_and_envelopes() {
    assert_eq!(
        list_senators_with(bad_opts()).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        get_senator_with(1, bad_opts()).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        get_senator_with(0, ClientOptions::default())
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        get_matter_with(1, bad_opts()).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        get_matter_with(0, ClientOptions::default())
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        list_senators_with(serve(404, String::new()))
            .unwrap_err()
            .kind,
        ApiErrorKind::NotFound
    );
    assert_eq!(
        get_senator_with(1, serve(404, String::new()))
            .unwrap_err()
            .kind,
        ApiErrorKind::NotFound
    );
    assert_eq!(
        get_matter_with(1, serve(404, String::new()))
            .unwrap_err()
            .kind,
        ApiErrorKind::NotFound
    );
    let empty_list =
        r#"{"ListaParlamentarEmExercicio":{"Parlamentares":{"Parlamentar":[]}}}"#.to_owned();
    assert_eq!(list_senators_with(serve(200, empty_list)).unwrap(), vec![]);
    assert_eq!(
        get_senator_with(1, serve(200, r#"{"DetalheParlamentar":{}}"#.to_owned())).unwrap(),
        None
    );
    let one_senator = format!(r#"{{"DetalheParlamentar":{{"Parlamentar":{GOOD_SENATOR}}}}}"#);
    assert!(
        get_senator_with(1, serve(200, one_senator))
            .unwrap()
            .is_some()
    );
    assert_eq!(
        get_matter_with(1, serve(200, "[]".to_owned())).unwrap(),
        None
    );
    assert!(
        get_matter_with(1, serve(200, format!("[{GOOD_MATTER}]")))
            .unwrap()
            .is_some()
    );
    for body in [
        "not json",
        "[]",
        "{}",
        r#"{"ListaParlamentarEmExercicio":[]}"#,
        r#"{"ListaParlamentarEmExercicio":{}}"#,
        r#"{"ListaParlamentarEmExercicio":{"Parlamentares":[]}}"#,
        r#"{"ListaParlamentarEmExercicio":{"Parlamentares":{}}}"#,
    ] {
        upstream(list_senators_with(serve(200, body.to_owned())));
    }
    for body in ["[]", "{}", r#"{"DetalheParlamentar":[]}"#] {
        upstream(get_senator_with(1, serve(200, body.to_owned())));
    }
    for body in [
        "not json",
        "{}",
        format!("[{GOOD_MATTER},{GOOD_MATTER}]").as_str(),
        "[123]",
    ] {
        upstream(get_matter_with(1, serve(200, body.to_owned())));
    }
}
