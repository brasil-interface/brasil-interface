use brasil_interface_crypto::{Options, Purpose, inspect};
use serde_json::Value;
use std::path::Path;

#[test]
fn shared_cases_pass_in_rust() {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../spec/cases/icpCertificate.json");
    let doc: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    for tc in doc["cases"].as_array().unwrap() {
        let id = tc["id"].as_str().unwrap();
        let pem = tc["args"][0].as_str().unwrap();
        let opts_val = &tc["options"];
        let intermediates = opts_val["intermediatesPem"]
            .as_array()
            .map(|a| a.iter().map(|v| v.as_str().unwrap().to_string()).collect())
            .unwrap_or_default();
        let roots = opts_val["rootsPem"]
            .as_array()
            .map(|a| a.iter().map(|v| v.as_str().unwrap().to_string()).collect())
            .unwrap_or_default();
        let now = opts_val["now"].as_str().map(String::from);
        let purpose = match opts_val["purpose"].as_str() {
            Some("signing") => Some(Purpose::Signing),
            Some("clientAuth") => Some(Purpose::ClientAuth),
            _ => Some(Purpose::Any),
        };
        let opts = Options {
            intermediates_pem: intermediates,
            roots_pem: roots,
            now,
            purpose,
        };
        if let Some(err_exp) = tc["expect"].get("error") {
            let err = inspect(pem, &opts).expect_err(id);
            assert_eq!(err.kind, err_exp["kind"].as_str().unwrap(), "{id}");
            if let Some(rule) = err_exp.get("rule").and_then(Value::as_str) {
                assert_eq!(err.rule, rule, "{id}");
            }
            if let Some(field) = err_exp.get("field").and_then(Value::as_str) {
                assert_eq!(err.field, Some(field), "{id}");
            }
            continue;
        }
        let info = inspect(pem, &opts).expect(id);
        let want = &tc["expect"]["returns"];
        assert_eq!(info.kind, want["kind"].as_str().unwrap(), "{id}");
        assert_eq!(info.cpf.as_deref(), want["cpf"].as_str(), "{id}");
        assert_eq!(info.cnpj.as_deref(), want["cnpj"].as_str(), "{id}");
        assert_eq!(
            info.chain_valid,
            want["chainValid"].as_bool().unwrap(),
            "{id}"
        );
        assert_eq!(
            info.revocation,
            want["revocation"].as_str().unwrap(),
            "{id}"
        );
        assert_eq!(info.status, want["status"].as_str().unwrap(), "{id}");
        assert_eq!(
            info.failure_reason.as_deref(),
            want["failureReason"].as_str(),
            "{id}"
        );
    }
}
