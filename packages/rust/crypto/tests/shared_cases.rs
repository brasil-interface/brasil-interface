use brasil_interface_crypto::{Options, Purpose, inspect};
use serde_json::Value;
use std::path::Path;

/// Every case that fails is listed, not only the first.
#[test]
fn shared_cases_pass_in_rust() {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../spec/cases/icpCertificate.json");
    let doc: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let cases = doc["cases"].as_array().unwrap();
    let failed: Vec<String> = cases.iter().filter_map(|tc| check(tc).err()).collect();
    assert!(failed.is_empty(), "{}", failed.join("\n"));
}

fn texts(list: &Value) -> Vec<String> {
    let items = list.as_array().into_iter().flatten();
    items.map(|v| v.as_str().unwrap().to_string()).collect()
}

fn check(tc: &Value) -> Result<(), String> {
    let id = tc["id"].as_str().unwrap();
    let opts = Options {
        intermediates_pem: texts(&tc["options"]["intermediatesPem"]),
        roots_pem: texts(&tc["options"]["rootsPem"]),
        now: tc["options"]["now"].as_str().map(String::from),
        purpose: match tc["options"]["purpose"].as_str() {
            Some("signing") => Some(Purpose::Signing),
            Some("clientAuth") => Some(Purpose::ClientAuth),
            _ => Some(Purpose::Any),
        },
    };
    let got = inspect(tc["args"][0].as_str().unwrap(), &opts);
    let want = &tc["expect"]["returns"];
    let same = match (&got, tc["expect"].get("error")) {
        (Err(err), Some(want)) => {
            err.kind == want["kind"]
                && err.rule == want["rule"]
                && (want["field"].is_null() || err.field == want["field"].as_str())
        }
        (Ok(info), None) => {
            // A list holds the reasons the rule allows (icpCertificate.R3).
            let reasons = match &want["failureReason"] {
                Value::Array(list) => list.iter().map(Value::as_str).collect(),
                one => vec![one.as_str()],
            };
            info.kind == want["kind"]
                && info.cpf.as_deref() == want["cpf"].as_str()
                && info.cnpj.as_deref() == want["cnpj"].as_str()
                && info.chain_valid == want["chainValid"]
                && info.revocation == want["revocation"]
                && info.status == want["status"]
                && (want["purposes"].is_null()
                    || want["purposes"] == serde_json::json!(info.purposes))
                && reasons.contains(&info.failure_reason.as_deref())
        }
        _ => false,
    };
    if same {
        Ok(())
    } else {
        Err(format!("{id}: got {got:?}"))
    }
}
