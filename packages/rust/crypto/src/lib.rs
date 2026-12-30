//! Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates.
//! Uses the `openssl` crate (`X509StoreContext`); kept out of `brasili` CLI (DEC-601).

pub mod roots;

use openssl::asn1::Asn1Time;
use openssl::stack::Stack;
use openssl::x509::store::X509StoreBuilder;
use openssl::x509::verify::X509VerifyFlags;
use openssl::x509::{X509, X509StoreContext};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Purpose {
    Any,
    Signing,
    ClientAuth,
}

#[derive(Debug, Clone, Default)]
pub struct Options {
    pub intermediates_pem: Vec<String>,
    pub roots_pem: Vec<String>,
    pub now_epoch: Option<i64>,
    pub purpose: Option<Purpose>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Info {
    pub kind: String,
    pub cpf: Option<String>,
    pub cnpj: Option<String>,
    pub chain_valid: bool,
    pub revocation: String,
    pub status: String,
    pub failure_reason: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Error {
    pub kind: &'static str,
    pub function: &'static str,
    pub message: String,
    pub rule: &'static str,
}

pub fn inspect(cert_pem: &str, opts: &Options) -> Result<Info, Error> {
    if !cert_pem.contains("BEGIN CERTIFICATE") {
        return Err(Error {
            kind: "invalid_input",
            function: "icpCertificate.inspect",
            message: "invalid PEM certificate".to_string(),
            rule: "icpCertificate.R1",
        });
    }
    let cert = X509::from_pem(cert_pem.as_bytes()).map_err(|_| Error {
        kind: "invalid_input",
        function: "icpCertificate.inspect",
        message: "invalid PEM certificate".to_string(),
        rule: "icpCertificate.R1",
    })?;

    let (chain_valid, failure_reason) = verify_chain(&cert, opts);
    Ok(Info {
        kind: "other".to_string(),
        cpf: None,
        cnpj: None,
        chain_valid,
        revocation: "not_checked".to_string(),
        status: if chain_valid {
            "chain_ok_revocation_unchecked".to_string()
        } else {
            "invalid".to_string()
        },
        failure_reason,
    })
}

fn verify_chain(cert: &X509, opts: &Options) -> (bool, Option<String>) {
    if let Ok(pkey) = cert.public_key() {
        if let Ok(rsa) = pkey.rsa() {
            if rsa.size() * 8 < 2048 {
                return (false, Some("weak_algorithm".to_string()));
            }
        }
    }
    let mut store_builder = match X509StoreBuilder::new() {
        Ok(b) => b,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    let roots_src: Vec<&str> = if opts.roots_pem.is_empty() {
        roots::DEFAULT_ROOTS_PEM.to_vec()
    } else {
        opts.roots_pem.iter().map(String::as_str).collect()
    };
    for r in roots_src {
        match X509::from_pem(r.as_bytes()) {
            Ok(rc) => {
                if store_builder.add_cert(rc).is_err() {
                    return (false, Some("invalid_chain".to_string()));
                }
            }
            Err(_) => return (false, Some("invalid_chain".to_string())),
        }
    }
    if let Some(epoch) = opts.now_epoch {
        let _ = store_builder.set_flags(X509VerifyFlags::empty());
        if let Ok(t) = Asn1Time::from_unix(epoch) {
            if cert.not_before() > t.as_ref() {
                return (false, Some("not_yet_valid".to_string()));
            }
            if cert.not_after() < t.as_ref() {
                return (false, Some("expired".to_string()));
            }
        }
    }
    let store = store_builder.build();
    let mut chain = match Stack::new() {
        Ok(s) => s,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    for im in &opts.intermediates_pem {
        if let Ok(ic) = X509::from_pem(im.as_bytes()) {
            let _ = chain.push(ic);
        }
    }
    let mut ctx = match X509StoreContext::new() {
        Ok(c) => c,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    match ctx.init(&store, cert, &chain, |c| c.verify_cert()) {
        Ok(true) => (true, None),
        Ok(false) => (false, Some("unknown_root".to_string())),
        Err(_) => (false, Some("invalid_chain".to_string())),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::Command;

    fn make_chain() -> (String, String) {
        let dir = std::env::temp_dir().join(format!("rs_icp_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        let ca_key = dir.join("ca.key");
        let ca_crt = dir.join("ca.crt");
        let leaf_key = dir.join("leaf.key");
        let leaf_csr = dir.join("leaf.csr");
        let leaf_crt = dir.join("leaf.crt");
        assert!(Command::new("openssl")
            .args(["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", ca_key.to_str().unwrap(), "-out", ca_crt.to_str().unwrap(), "-subj", "/CN=TEST-ONLY ICP-Brasil Root", "-days", "3650"])
            .status().unwrap().success());
        assert!(Command::new("openssl")
            .args(["req", "-newkey", "rsa:2048", "-nodes", "-keyout", leaf_key.to_str().unwrap(), "-out", leaf_csr.to_str().unwrap(), "-subj", "/CN=TEST-ONLY Holder"])
            .status().unwrap().success());
        assert!(Command::new("openssl")
            .args(["x509", "-req", "-in", leaf_csr.to_str().unwrap(), "-CA", ca_crt.to_str().unwrap(), "-CAkey", ca_key.to_str().unwrap(), "-CAcreateserial", "-out", leaf_crt.to_str().unwrap(), "-days", "365"])
            .status().unwrap().success());
        let ca = std::fs::read_to_string(&ca_crt).unwrap();
        let leaf = std::fs::read_to_string(&leaf_crt).unwrap();
        let _ = std::fs::remove_dir_all(&dir);
        (ca, leaf)
    }

    #[test]
    fn valid_and_unknown_root() {
        let (ca, leaf) = make_chain();
        let ok = inspect(&leaf, &Options { roots_pem: vec![ca], ..Default::default() }).unwrap();
        assert!(ok.chain_valid);
        assert_eq!(ok.status, "chain_ok_revocation_unchecked");
        assert_eq!(ok.revocation, "not_checked");

        let unknown = inspect(&leaf, &Options::default()).unwrap();
        assert!(!unknown.chain_valid);
        assert_eq!(unknown.status, "invalid");
        assert_eq!(unknown.failure_reason.as_deref(), Some("unknown_root"));

        assert!(inspect("not-a-pem", &Options::default()).is_err());
    }
}
