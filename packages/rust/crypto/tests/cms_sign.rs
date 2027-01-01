use brasil_interface_crypto::cms_sign::{CmsSignInput, sign};
use std::fs;
use std::process::Command;

use std::sync::atomic::{AtomicU64, Ordering};

static COUNTER: AtomicU64 = AtomicU64::new(0);

fn make_test_pfx(bits: u32, password: &str) -> (Vec<u8>, Vec<u8>) {
    make_test_pfx_with(bits, password, "")
}

fn make_test_pfx_with(bits: u32, password: &str, other_pem: &str) -> (Vec<u8>, Vec<u8>) {
    let n = COUNTER.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!("rust-cms-{}-{bits}-{n}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let key = dir.join("k.pem");
    let crt = dir.join("c.pem");
    let pfx = dir.join("a1.p12");

    assert!(
        Command::new("openssl")
            .args([
                "req",
                "-x509",
                "-newkey",
                &format!("rsa:{bits}"),
                "-nodes",
                "-keyout",
                key.to_str().unwrap(),
                "-out",
                crt.to_str().unwrap(),
                "-subj",
                "/CN=TEST-ONLY A1 Signer",
                "-days",
                "365",
                "-set_serial",
                "0x1234",
                "-addext",
                "keyUsage=critical,digitalSignature,nonRepudiation",
            ])
            .status()
            .unwrap()
            .success()
    );

    let own = fs::read_to_string(&crt).unwrap();
    fs::write(&crt, own + other_pem).unwrap();
    assert!(
        Command::new("openssl")
            .args([
                "pkcs12",
                "-export",
                "-inkey",
                key.to_str().unwrap(),
                "-in",
                crt.to_str().unwrap(),
                "-out",
                pfx.to_str().unwrap(),
                "-passout",
                &format!("pass:{password}"),
            ])
            .status()
            .unwrap()
            .success()
    );

    let pfx_bytes = fs::read(&pfx).unwrap();
    let crt_bytes = fs::read(&crt).unwrap();
    let _ = fs::remove_dir_all(&dir);
    (pfx_bytes, crt_bytes)
}

fn runtime_pw() -> String {
    format!("pw-{}", std::process::id())
}

#[test]
fn sign_and_verify_with_openssl() {
    let pw = runtime_pw();
    let (pfx, crt) = make_test_pfx(2048, &pw);
    let content = b"TEST-ONLY document payload for detached CMS signing";
    let res = sign(&CmsSignInput {
        content,
        pfx: &pfx,
        password: &pw,
        hash_algorithm: "",
    })
    .unwrap();
    assert_eq!(res.format, "cms_detached_der");
    assert_eq!(res.hash_algorithm, "SHA-256");
    assert_eq!(res.signer_subject, "CN=TEST-ONLY A1 Signer");
    assert_eq!(res.signer_serial_number, "1234");

    let dir = std::env::temp_dir().join(format!("rust-cms-ver-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let doc = dir.join("doc.bin");
    let p7s = dir.join("sig.p7s");
    let ca = dir.join("ca.pem");
    let out = dir.join("out.bin");
    fs::write(&doc, content).unwrap();
    fs::write(&p7s, &res.signature).unwrap();
    fs::write(&ca, &crt).unwrap();

    assert!(
        Command::new("openssl")
            .args([
                "cms",
                "-verify",
                "-binary",
                "-inform",
                "DER",
                "-in",
                p7s.to_str().unwrap(),
                "-content",
                doc.to_str().unwrap(),
                "-CAfile",
                ca.to_str().unwrap(),
                "-no_check_time",
                "-out",
                out.to_str().unwrap(),
            ])
            .status()
            .unwrap()
            .success()
    );

    fs::write(&doc, b"TAMPERED").unwrap();
    assert!(
        !Command::new("openssl")
            .args([
                "cms",
                "-verify",
                "-binary",
                "-inform",
                "DER",
                "-in",
                p7s.to_str().unwrap(),
                "-content",
                doc.to_str().unwrap(),
                "-CAfile",
                ca.to_str().unwrap(),
                "-no_check_time",
                "-out",
                out.to_str().unwrap(),
            ])
            .status()
            .unwrap()
            .success()
    );
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn rejects_bad_inputs_without_leaking_password() {
    let pw = runtime_pw();
    let (pfx, _) = make_test_pfx(2048, &pw);
    let secret = format!("wrong-{pw}-999");
    let err = sign(&CmsSignInput {
        content: b"abc",
        pfx: &pfx,
        password: &secret,
        hash_algorithm: "SHA-256",
    })
    .unwrap_err();
    assert_eq!(err.kind, "invalid_input");
    assert_eq!(err.rule, "cmsSign.R2");
    assert!(!err.message.contains(&secret));

    let err_hash = sign(&CmsSignInput {
        content: b"abc",
        pfx: &pfx,
        password: &pw,
        hash_algorithm: "SHA-1",
    })
    .unwrap_err();
    assert_eq!(err_hash.kind, "invalid_argument");
    assert_eq!(err_hash.rule, "cmsSign.R4");

    let (weak, _) = make_test_pfx(1024, &pw);
    let err_weak = sign(&CmsSignInput {
        content: b"abc",
        pfx: &weak,
        password: &pw,
        hash_algorithm: "SHA-256",
    })
    .unwrap_err();
    assert_eq!(err_weak.kind, "invalid_input");
    assert_eq!(err_weak.rule, "cmsSign.R3");
}

/// A certificate next to the one of the signer. The key is made here, so that none is saved.
#[test]
fn refuses_a_file_with_a_relative_crl_name() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../spec/cases/icpCertificate.json"
    );
    let doc: serde_json::Value = serde_json::from_str(&fs::read_to_string(path).unwrap()).unwrap();
    let sign_next_to = |name: &str| {
        let id = format!("icpCertificate.inspect.{name}");
        let mut cases = doc["cases"].as_array().unwrap().iter();
        let case = cases.find(|c| c["id"] == id.as_str()).unwrap();
        let pw = runtime_pw();
        let (pfx, _) = make_test_pfx_with(2048, &pw, case["args"][0].as_str().unwrap());
        sign(&CmsSignInput {
            content: b"abc",
            pfx: &pfx,
            password: &pw,
            hash_algorithm: "SHA-256",
        })
    };
    assert!(sign_next_to("crl_full_urls").is_ok());
    let err = sign_next_to("crl_relative_name").unwrap_err();
    assert_eq!((err.kind, err.rule), ("invalid_input", "cmsSign.R2"));
}
