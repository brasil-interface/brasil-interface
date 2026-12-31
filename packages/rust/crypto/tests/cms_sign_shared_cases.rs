use brasil_interface_crypto::cms_sign::{CmsSignInput, sign};
use openssl::base64::decode_block;
use serde_json::Value;
use std::path::Path;

#[test]
fn cms_sign_shared_cases_pass_in_rust() {
    let path = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../spec/cases/cmsSign.json");
    let doc: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    for tc in doc["cases"].as_array().unwrap() {
        let id = tc["id"].as_str().unwrap();
        let arg = &tc["args"][0];
        let password = arg["password"].as_str().unwrap();
        let pfx = decode_block(arg["pfxBase64"].as_str().unwrap()).unwrap();
        let res = sign(&CmsSignInput {
            content: arg["contentUtf8"].as_str().unwrap().as_bytes(),
            pfx: &pfx,
            password,
            hash_algorithm: "",
        });
        if let Some(want) = tc["expect"].get("error") {
            let err = res.expect_err(id);
            assert_eq!(err.kind, want["kind"].as_str().unwrap(), "{id}");
            assert_eq!(err.rule, want["rule"].as_str().unwrap(), "{id}");
            assert_eq!(err.field, want["field"].as_str(), "{id}");
            assert!(!err.message.contains(password), "{id}");
            continue;
        }
        let want = &tc["expect"]["returns"];
        let got = res.expect(id);
        assert_eq!(got.format, want["format"].as_str().unwrap(), "{id}");
        assert_eq!(
            got.hash_algorithm,
            want["hashAlgorithm"].as_str().unwrap(),
            "{id}"
        );
        assert_eq!(
            got.signer_subject,
            want["signerSubject"].as_str().unwrap(),
            "{id}"
        );
        assert_eq!(
            got.signer_serial_number,
            want["signerSerialNumber"].as_str().unwrap(),
            "{id}"
        );
    }
}
