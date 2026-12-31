use brasil_interface_crypto::{Options, Purpose, inspect};
use std::process::Command;

fn make_chain(
    subj: &str,
    not_before: &str,
    not_after: &str,
    ku: &str,
    eku: Option<&str>,
    san: Option<&str>,
) -> (String, String) {
    let dir = std::env::temp_dir().join(format!("rs_icp_{}_{}", std::process::id(), subj.len()));
    let _ = std::fs::create_dir_all(&dir);
    let ca_key = dir.join("ca.key");
    let ca_crt = dir.join("ca.crt");
    let leaf_key = dir.join("leaf.key");
    let leaf_csr = dir.join("leaf.csr");
    let leaf_crt = dir.join("leaf.crt");
    let ext_cfg = dir.join("ext.cnf");
    assert!(
        Command::new("openssl")
            .args([
                "req",
                "-x509",
                "-newkey",
                "rsa:2048",
                "-nodes",
                "-keyout",
                ca_key.to_str().unwrap(),
                "-out",
                ca_crt.to_str().unwrap(),
                "-subj",
                "/CN=TEST-ONLY ICP-Brasil Root",
                "-days",
                "3650",
            ])
            .status()
            .unwrap()
            .success()
    );
    assert!(
        Command::new("openssl")
            .args([
                "req",
                "-newkey",
                "rsa:2048",
                "-nodes",
                "-keyout",
                leaf_key.to_str().unwrap(),
                "-out",
                leaf_csr.to_str().unwrap(),
                "-subj",
                subj,
            ])
            .status()
            .unwrap()
            .success()
    );
    let mut ext = format!("keyUsage = critical, {ku}\n");
    if let Some(e) = eku {
        ext.push_str(&format!("extendedKeyUsage = {e}\n"));
    }
    if let Some(s) = san {
        ext.push_str(&format!("subjectAltName = {s}\n"));
    }
    std::fs::write(&ext_cfg, ext).unwrap();
    assert!(
        Command::new("openssl")
            .args([
                "x509",
                "-req",
                "-in",
                leaf_csr.to_str().unwrap(),
                "-CA",
                ca_crt.to_str().unwrap(),
                "-CAkey",
                ca_key.to_str().unwrap(),
                "-CAcreateserial",
                "-out",
                leaf_crt.to_str().unwrap(),
                "-extfile",
                ext_cfg.to_str().unwrap(),
                "-not_before",
                not_before,
                "-not_after",
                not_after,
            ])
            .status()
            .unwrap()
            .success()
    );
    let ca = std::fs::read_to_string(&ca_crt).unwrap();
    let leaf = std::fs::read_to_string(&leaf_crt).unwrap();
    let _ = std::fs::remove_dir_all(&dir);
    (ca, leaf)
}

#[test]
fn forged_cn_ou_cannot_fake_holder_or_purpose() {
    let (ca, leaf) = make_chain(
        "/CN=2.16.76.1.3.1:010119901234567890900000000000/OU=TLS Web Client Authentication",
        "20260101000000Z",
        "20280101000000Z",
        "digitalSignature",
        None,
        None,
    );
    let info = inspect(
        &leaf,
        &Options {
            roots_pem: vec![ca],
            now: Some("2027-06-01".to_string()),
            purpose: Some(Purpose::ClientAuth),
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(info.kind, "other");
    assert_eq!(info.cpf, None);
    assert!(!info.chain_valid);
    assert_eq!(info.failure_reason.as_deref(), Some("wrong_purpose"));
}

#[test]
fn rejects_impossible_dates_and_reads_san_othername() {
    let (ca, leaf) = make_chain(
        "/CN=TEST-ONLY Holder",
        "20260101000000Z",
        "20280101000000Z",
        "digitalSignature",
        None,
        Some("otherName:2.16.76.1.3.1;UTF8:010119901234567890900000000000"),
    );
    let ok = inspect(
        &leaf,
        &Options {
            roots_pem: vec![ca],
            now: Some("2027-06-01".to_string()),
            purpose: Some(Purpose::Signing),
            ..Default::default()
        },
    )
    .unwrap();
    assert!(ok.chain_valid);
    assert_eq!(ok.kind, "eCPF");
    assert_eq!(ok.cpf.as_deref(), Some("12345678909"));
    assert_eq!(ok.valid_from, "2026-01-01");
    assert_eq!(ok.valid_until, "2028-01-01");

    assert!(
        inspect(
            &leaf,
            &Options {
                now: Some("2026-02-31".to_string()),
                ..Default::default()
            },
        )
        .is_err()
    );
}

#[test]
fn size_of_all_intermediates_is_limited_before_the_certificate_is_read() {
    let mut opts = Options {
        intermediates_pem: vec!["x".repeat(65_536); 8],
        ..Default::default()
    };
    let err = inspect("not-a-pem", &opts).unwrap_err();
    assert_eq!(err.kind, "invalid_input");
    opts.intermediates_pem.push("x".to_string());
    let err = inspect("not-a-pem", &opts).unwrap_err();
    assert_eq!(err.kind, "invalid_argument");
    assert_eq!(err.rule, "icpCertificate.R1");
    assert_eq!(err.field, Some("intermediatesPem"));
}

#[test]
fn malformed_certificates_give_invalid_input_or_a_result() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../spec/domains/icpCertificate/malformed.json"
    );
    let doc: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let opts = Options {
        intermediates_pem: vec![doc["ca"].as_str().unwrap().to_string()],
        roots_pem: vec![doc["root"].as_str().unwrap().to_string()],
        now: doc["now"].as_str().map(String::from),
        ..Default::default()
    };
    for list in ["malformed", "refused", "noHolder"] {
        for (id, pem) in doc[list].as_object().unwrap() {
            match inspect(pem.as_str().unwrap(), &opts) {
                Err(err) => assert_eq!(err.kind, "invalid_input", "{id}"),
                Ok(info) => {
                    assert!(list != "refused" || !info.chain_valid, "{id}");
                    assert!(list != "noHolder" || info.cpf.is_none(), "{id}");
                }
            }
        }
    }
}

#[test]
fn refuses_crl_addresses_that_cannot_be_read() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../spec/cases/icpCertificate.json"
    );
    let doc: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let mut cases = doc["cases"].as_array().unwrap().iter();
    let case = cases.find(|c| c["id"] == "icpCertificate.inspect.crl_full_urls");
    let pem = case.unwrap()["args"][0].as_str().unwrap();
    let mut der = openssl::x509::X509::from_pem(pem.as_bytes())
        .unwrap()
        .to_der()
        .unwrap();
    // The identifier of the extension, then the tag and the length of its value, then the list.
    let at = der
        .windows(3)
        .position(|w| w == [0x55, 0x1d, 0x1f])
        .unwrap()
        + 5;
    assert_eq!(der[at], 0x30);
    der[at] = 0x31;
    let text = openssl::base64::encode_block(&der);
    let pem = format!("-----BEGIN CERTIFICATE-----\n{text}\n-----END CERTIFICATE-----\n");
    let err = inspect(&pem, &Options::default()).unwrap_err();
    assert_eq!(err.kind, "invalid_input");
}

#[test]
fn deep_nesting_gives_invalid_input_or_a_result_on_a_small_stack() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../spec/domains/icpCertificate/nested.json"
    );
    let doc: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let text = |value: &serde_json::Value| value.as_str().unwrap().to_string();
    let run = move || {
        let check = |id: &str, leaf: String, cas: Vec<String>| {
            let opts = Options {
                intermediates_pem: cas,
                roots_pem: vec![text(&doc["root"])],
                now: Some(text(&doc["now"])),
                ..Default::default()
            };
            if let Err(err) = inspect(&leaf, &opts) {
                assert_eq!(err.kind, "invalid_input", "{id}");
            }
        };
        for (id, pem) in doc["certificates"].as_object().unwrap() {
            check(id, text(pem), vec![text(&doc["ca"])]);
        }
        for (id, pem) in doc["intermediates"].as_object().unwrap() {
            check(id, text(&doc["leaf"]), vec![text(pem), text(&doc["ca"])]);
        }
    };
    let thread = std::thread::Builder::new().stack_size(256 * 1024);
    thread.spawn(run).unwrap().join().unwrap();
}

#[test]
fn an_extension_that_cannot_be_read_does_not_pass_signing() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../../spec/domains/icpCertificate/signing.json"
    );
    let doc: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let opts = Options {
        intermediates_pem: vec![doc["ca"].as_str().unwrap().to_string()],
        roots_pem: vec![doc["root"].as_str().unwrap().to_string()],
        now: doc["now"].as_str().map(String::from),
        purpose: Some(Purpose::Signing),
    };
    for (id, pem) in doc["refused"].as_object().unwrap() {
        match inspect(pem.as_str().unwrap(), &opts) {
            Err(err) => assert_eq!(err.kind, "invalid_input", "{id}"),
            Ok(info) => assert!(!info.chain_valid, "{id}"),
        }
    }
}

#[test]
fn the_roots_of_the_package_pass() {
    let opts = Options {
        now: Some("2026-06-01".to_string()),
        ..Default::default()
    };
    for root in brasil_interface_crypto::roots::DEFAULT_ROOTS_PEM {
        assert!(inspect(root, &opts).unwrap().chain_valid);
    }
}

#[test]
fn root_over_the_pem_limit_is_handled_as_a_malformed_one() {
    let (ca, leaf) = make_chain(
        "/CN=TEST-ONLY Holder of a long root",
        "20260101000000Z",
        "20280101000000Z",
        "digitalSignature",
        None,
        None,
    );
    let long = format!("{ca}{}", "x".repeat(65_537 - ca.len()));
    for root in ["not-a-pem".to_string(), long] {
        let opts = Options {
            roots_pem: vec![root],
            now: Some("2027-06-01".to_string()),
            ..Default::default()
        };
        let info = inspect(&leaf, &opts).unwrap();
        assert_eq!(info.failure_reason.as_deref(), Some("invalid_chain"));
    }
}

#[test]
fn hostile_chains_end_fast() {
    let text = |v: &serde_json::Value| v.as_str().unwrap().to_string();
    for file in ["hostile-chains.json", "hostile-chains-signed.json"] {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../spec/domains/icpCertificate")
            .join(file);
        let doc: serde_json::Value =
            serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for set in doc["sets"].as_array().unwrap() {
            let intermediates_pem: Vec<String> = set["intermediates"]
                .as_array()
                .unwrap()
                .iter()
                .map(text)
                .collect();
            for roots_pem in [vec![], vec![text(&doc["root"])]] {
                let opts = Options {
                    intermediates_pem: intermediates_pem.clone(),
                    roots_pem,
                    now: Some(text(&doc["now"])),
                    ..Default::default()
                };
                let start = std::time::Instant::now();
                let info = inspect(&text(&set["leaf"]), &opts).unwrap();
                assert!(start.elapsed() < std::time::Duration::from_secs(2));
                assert!(!info.chain_valid);
                assert_eq!(info.failure_reason.as_deref(), Some("unknown_root"));
            }
        }
    }
}
