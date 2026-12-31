use brasil_interface_crypto::cms_sign::{CmsSignInput, sign};
use openssl::base64::decode_block;
use openssl::cms::{CMSOptions, CmsContentInfo};
use serde_json::Value;
use std::path::Path;

/// The signature covers signed attributes, and those cover the content.
fn assert_signs(der: &[u8], content: &str) {
    let mut cms = CmsContentInfo::from_der(der).unwrap();
    let flags = CMSOptions::NO_SIGNER_CERT_VERIFY | CMSOptions::BINARY;
    cms.verify(None, None, Some(content.as_bytes()), None, flags)
        .unwrap();
    // The OID of messageDigest, which only signed attributes hold here.
    let message_digest = b"\x2a\x86\x48\x86\xf7\x0d\x01\x09\x04";
    assert!(der.windows(9).any(|bytes| bytes == message_digest));
}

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
            hash_algorithm: arg["hashAlgorithm"].as_str().unwrap_or(""),
        });
        if arg.get("hashAlgorithm").is_some() {
            // cmsSign.R4: the openssl crate signs CMS with SHA-256 only.
            let err = res.expect_err(id);
            assert_eq!((err.kind, err.rule), ("invalid_argument", "cmsSign.R4"));
            continue;
        }
        if let Some(want) = tc["expect"].get("error") {
            let err = res.expect_err(id);
            assert_eq!(err.kind, want["kind"].as_str().unwrap(), "{id}");
            assert_eq!(err.rule, want["rule"].as_str().unwrap(), "{id}");
            assert_eq!(err.field, want["field"].as_str(), "{id}");
            assert!(
                password.is_empty() || !err.message.contains(password),
                "{id}"
            );
            continue;
        }
        let want = &tc["expect"]["returns"];
        let got = res.expect(id);
        assert_signs(&got.signature, arg["contentUtf8"].as_str().unwrap());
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
