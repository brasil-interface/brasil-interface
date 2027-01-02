use std::io::{Read, Write};
use std::net::TcpListener;

use serde_json::{Value, from_str, json};

use super::*;

fn serve_once(status: u16, body: &str) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let payload = body.to_owned();
    std::thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let mut buf = [0_u8; 2048];
        let _ = stream.read(&mut buf);
        let resp = format!(
            "HTTP/1.1 {status} OK\r\ncontent-type: application/json\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{payload}",
            payload.len()
        );
        let _ = stream.write_all(resp.as_bytes());
    });
    format!("http://{addr}")
}

fn bad_opts() -> ClientOptions {
    ClientOptions {
        timeout: Some(std::time::Duration::ZERO),
        ..ClientOptions::default()
    }
}

fn deputy_summary_json() -> Value {
    json!({
        "id": 220_538,
        "nome": "Dep",
        "siglaPartido": "PT",
        "siglaUf": "RR",
        "idLegislatura": 57,
        "urlFoto": null,
        "email": null
    })
}

fn deputy_json() -> Value {
    json!({
        "id": 220_538,
        "nomeCivil": "Nome",
        "ultimoStatus": {
            "nome": "Albuquerque",
            "siglaPartido": "REPUBLICANOS",
            "siglaUf": "RR",
            "idLegislatura": 57,
            "situacao": "Exercício",
            "email": "dep@camara.leg.br",
            "urlFoto": null,
            "gabinete": null
        },
        "escolaridade": null,
        "ufNascimento": null,
        "municipioNascimento": null,
        "urlWebsite": null
    })
}

fn bill_json() -> Value {
    json!({
        "id": 2_196_833,
        "siglaTipo": "PEC",
        "codTipo": 136,
        "numero": 45,
        "ano": 2019,
        "ementa": "Ementa",
        "dataApresentacao": null,
        "descricaoTipo": null,
        "ementaDetalhada": null,
        "keywords": null,
        "statusProposicao": null,
        "urlInteiroTeor": null
    })
}

#[test]
fn validates_bill_type_and_int_fields() {
    let client = Client::new("camara.test", BASE_URL, ClientOptions::default()).unwrap();
    assert_eq!(check_bill_type("f", " pec ").unwrap(), "PEC");
    assert_eq!(
        check_bill_type("f", &"a".repeat(10)).unwrap(),
        "A".repeat(10)
    );
    assert_eq!(
        check_bill_type("f", &"a".repeat(11)).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        check_bill_type("f", &"x".repeat(257)).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        check_bill_type("f", "ıſ").unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    let zero = serde_json::value::to_raw_value(&0).unwrap();
    assert_eq!(
        check_int_field(&client, &zero, 1).unwrap_err().kind,
        ApiErrorKind::Upstream
    );
}

#[test]
fn rejects_malformed_deputy_and_bill_fields_as_upstream() {
    let client = Client::new("camara.test", BASE_URL, ClientOptions::default()).unwrap();
    for (field, val) in [
        ("id", json!(0)),
        ("idLegislatura", json!(-1)),
        ("urlFoto", json!(1)),
        ("email", json!(1)),
    ] {
        let mut obj = deputy_summary_json();
        obj[field] = val;
        let raw: RawDeputySummary = from_str(&obj.to_string()).unwrap();
        assert_eq!(
            deputy_summary(&client, raw).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }

    for (field, val) in [
        ("id", json!(0)),
        ("escolaridade", json!(1)),
        ("ufNascimento", json!(1)),
        ("municipioNascimento", json!(1)),
        ("urlWebsite", json!(1)),
    ] {
        let mut obj = deputy_json();
        obj[field] = val;
        let raw: RawDeputy = from_str(&obj.to_string()).unwrap();
        assert_eq!(
            deputy_detail(&client, raw).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }

    for (field, val) in [
        ("idLegislatura", json!(-1)),
        ("situacao", json!(1)),
        ("urlFoto", json!(1)),
        ("email", json!(1)),
        ("gabinete", json!("bad")),
    ] {
        let mut obj = deputy_json();
        obj["ultimoStatus"][field] = val;
        let raw: RawDeputy = from_str(&obj.to_string()).unwrap();
        assert_eq!(
            deputy_detail(&client, raw).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }

    for cabinet in [json!({ "email": 1 }), json!({})] {
        let mut obj = deputy_json();
        obj["ultimoStatus"]["email"] = Value::Null;
        obj["ultimoStatus"]["gabinete"] = cabinet;
        let raw: RawDeputy = from_str(&obj.to_string()).unwrap();
        assert_eq!(
            deputy_detail(&client, raw).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }

    for (field, val) in [
        ("id", json!(0)),
        ("codTipo", json!(-1)),
        ("numero", json!(-1)),
        ("ano", json!(-1)),
        ("dataApresentacao", json!(1)),
    ] {
        let mut obj = bill_json();
        obj[field] = val;
        let raw: RawBillSummary = from_str(&obj.to_string()).unwrap();
        assert_eq!(
            bill_summary(&client, raw).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }

    for (field, val) in [
        ("id", json!(0)),
        ("codTipo", json!(-1)),
        ("numero", json!(-1)),
        ("ano", json!(-1)),
        ("dataApresentacao", json!(1)),
        ("descricaoTipo", json!(1)),
        ("ementaDetalhada", json!(1)),
        ("keywords", json!(1)),
        ("urlInteiroTeor", json!(1)),
        ("statusProposicao", json!("bad")),
    ] {
        let mut obj = bill_json();
        obj[field] = val;
        let raw: RawBill = from_str(&obj.to_string()).unwrap();
        assert_eq!(
            bill_detail(&client, raw).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }

    for field in ["descricaoSituacao", "siglaOrgao"] {
        let mut obj = bill_json();
        obj["statusProposicao"] = json!({ "descricaoSituacao": null, "siglaOrgao": null });
        obj["statusProposicao"][field] = json!(1);
        let raw: RawBill = from_str(&obj.to_string()).unwrap();
        assert_eq!(
            bill_detail(&client, raw).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }
}

fn opts_for(status: u16, body: &str) -> ClientOptions {
    ClientOptions {
        base_url: Some(serve_once(status, body)),
        ..ClientOptions::default()
    }
}

#[test]
fn maps_null_cabinet_and_status_and_handles_http_errors() {
    let client = Client::new("camara.test", BASE_URL, ClientOptions::default()).unwrap();
    let raw_dep: RawDeputy = from_str(&deputy_json().to_string()).unwrap();
    assert_eq!(
        deputy_detail(&client, raw_dep).unwrap().email.as_deref(),
        Some("dep@camara.leg.br")
    );

    let bill_val = bill_json();
    let raw_bill: RawBill = from_str(&bill_val.to_string()).unwrap();
    let bill = bill_detail(&client, raw_bill).unwrap();
    assert!(bill.status.is_none());
    assert!(bill.status_body.is_none());

    let mut cab_ok = deputy_json();
    cab_ok["ultimoStatus"]["email"] = Value::Null;
    cab_ok["ultimoStatus"]["gabinete"] = json!({ "email": "cab@camara.leg.br" });
    assert_eq!(
        get_deputy_with(
            220_538,
            opts_for(200, &json!({ "dados": cab_ok }).to_string())
        )
        .unwrap()
        .unwrap()
        .email
        .as_deref(),
        Some("cab@camara.leg.br")
    );
    assert_eq!(
        list_deputies_with(
            "RR",
            opts_for(
                200,
                &json!({ "dados": [deputy_summary_json()] }).to_string()
            )
        )
        .unwrap()
        .len(),
        1
    );
    assert_eq!(
        list_deputies_with("RR", opts_for(200, &json!({ "dados": [] }).to_string())).unwrap(),
        []
    );
    assert_eq!(
        get_deputy_with(220_538, opts_for(200, "{}"))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
    assert!(
        get_deputy_with(220_538, opts_for(404, ""))
            .unwrap()
            .is_none()
    );
    assert!(get_deputy_with(220_538, opts_for(400, "err")).is_err());
    assert!(list_deputies_with("RR", opts_for(400, "err")).is_err());
    assert_eq!(
        list_deputies_with("RR", opts_for(200, "{}"))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
}

#[test]
fn handles_bill_and_default_option_errors() {
    let bill_val = bill_json();
    assert_eq!(
        list_bills_with("PEC", 2023, 1, opts_for(200, "{}"))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
    let mut bad_bill = bill_val.clone();
    bad_bill["id"] = json!(0);
    assert_eq!(
        list_bills_with(
            "PEC",
            2023,
            1,
            opts_for(
                200,
                &json!({ "dados": [bad_bill], "links": [] }).to_string()
            )
        )
        .unwrap_err()
        .kind,
        ApiErrorKind::Upstream
    );
    assert_eq!(
        list_bills_with(
            "PEC",
            2023,
            1,
            opts_for(
                200,
                &json!({ "dados": [bill_val], "links": [{ "rel": "next" }] }).to_string()
            )
        )
        .unwrap()
        .items
        .len(),
        1
    );
    assert_eq!(
        list_bills_with("PEC", 1800, 1, ClientOptions::default())
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        list_bills_with("PEC", 2023, 0, ClientOptions::default())
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidArgument
    );
    assert!(list_bills_with("PEC", 2023, 1, opts_for(400, "err")).is_err());
    assert!(
        get_bill_with(
            2_196_833,
            opts_for(200, &json!({ "dados": bill_val }).to_string())
        )
        .unwrap()
        .is_some()
    );
    assert_eq!(
        get_bill_with(2_196_833, opts_for(200, "{}"))
            .unwrap_err()
            .kind,
        ApiErrorKind::Upstream
    );
    assert!(
        get_bill_with(2_196_833, opts_for(404, ""))
            .unwrap()
            .is_none()
    );
    assert!(get_bill_with(2_196_833, opts_for(400, "err")).is_err());

    assert_eq!(
        list_deputies_with("RR", bad_opts()).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        list_bills_with("PEC", 2023, 1, bad_opts())
            .unwrap_err()
            .kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        get_deputy_with(1, bad_opts()).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );
    assert_eq!(
        get_bill_with(1, bad_opts()).unwrap_err().kind,
        ApiErrorKind::InvalidArgument
    );

    assert!(list_deputies("XX").is_err());
    assert!(get_deputy(0).is_err());
    assert!(list_bills("", 2023, 1).is_err());
    assert!(get_bill(0).is_err());
}
