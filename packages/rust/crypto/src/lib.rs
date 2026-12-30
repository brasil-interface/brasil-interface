//! Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates.
//! Uses the `openssl` crate (`X509StoreContext`); kept out of `brasili` CLI (DEC-601).

pub mod roots;

use openssl::nid::Nid;
use openssl::stack::Stack;
use openssl::x509::store::X509StoreBuilder;
use openssl::x509::verify::X509VerifyParam;
use openssl::x509::{X509, X509Ref, X509StoreContext};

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
    pub now: Option<String>,
    pub purpose: Option<Purpose>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Info {
    pub kind: String,
    pub cpf: Option<String>,
    pub cnpj: Option<String>,
    pub subject: String,
    pub issuer: String,
    pub serial_number: String,
    pub valid_from: String,
    pub valid_until: String,
    pub purposes: Vec<String>,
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
    pub field: Option<&'static str>,
}

pub fn inspect(cert_pem: &str, opts: &Options) -> Result<Info, Error> {
    let check_epoch = match &opts.now {
        Some(s) => Some(parse_iso_date_utc(s)?),
        None => None,
    };
    let purpose = opts.purpose.unwrap_or(Purpose::Any);

    if !cert_pem.contains("BEGIN CERTIFICATE") {
        return Err(Error {
            kind: "invalid_input",
            function: "icpCertificate.inspect",
            message: "invalid PEM certificate".to_string(),
            rule: "icpCertificate.R1",
            field: None,
        });
    }
    let cert = X509::from_pem(cert_pem.as_bytes()).map_err(|_| Error {
        kind: "invalid_input",
        function: "icpCertificate.inspect",
        message: "invalid PEM certificate".to_string(),
        rule: "icpCertificate.R1",
        field: None,
    })?;

    let text = String::from_utf8_lossy(&cert.to_text().unwrap_or_default()).into_owned();
    let (kind, cpf, cnpj) = extract_icp_holder(&text);
    let purposes = extract_purposes(&text);
    let (chain_valid, failure_reason) = verify_chain(&cert, &text, opts, check_epoch, purpose);

    Ok(Info {
        kind,
        cpf,
        cnpj,
        subject: format_name(cert.subject_name()),
        issuer: format_name(cert.issuer_name()),
        serial_number: cert
            .serial_number()
            .to_bn()
            .and_then(|b| b.to_hex_str())
            .map(|s| s.to_lowercase())
            .unwrap_or_default(),
        valid_from: cert.not_before().to_string(),
        valid_until: cert.not_after().to_string(),
        purposes,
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

fn verify_chain(
    cert: &X509,
    text: &str,
    opts: &Options,
    check_epoch: Option<i64>,
    purpose: Purpose,
) -> (bool, Option<String>) {
    if is_weak_sig(cert) || is_weak_rsa(cert) {
        return (false, Some("weak_algorithm".to_string()));
    }
    if !matches_purpose(text, purpose) {
        return (false, Some("wrong_purpose".to_string()));
    }

    let mut store_builder = match X509StoreBuilder::new() {
        Ok(b) => b,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    if let Some(epoch) = check_epoch {
        let mut param = match X509VerifyParam::new() {
            Ok(p) => p,
            Err(_) => return (false, Some("invalid_chain".to_string())),
        };
        param.set_time(epoch);
        if store_builder.set_param(&param).is_err() {
            return (false, Some("invalid_chain".to_string()));
        }
    }

    let roots_src: Vec<&str> = if opts.roots_pem.is_empty() {
        roots::DEFAULT_ROOTS_PEM.to_vec()
    } else {
        opts.roots_pem.iter().map(String::as_str).collect()
    };
    for r in roots_src {
        match X509::from_pem(r.as_bytes()) {
            Ok(rc) => {
                if is_weak_rsa(&rc) {
                    return (false, Some("weak_algorithm".to_string()));
                }
                if store_builder.add_cert(rc).is_err() {
                    return (false, Some("invalid_chain".to_string()));
                }
            }
            Err(_) => return (false, Some("invalid_chain".to_string())),
        }
    }

    let mut chain = match Stack::new() {
        Ok(s) => s,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    for im in &opts.intermediates_pem {
        match X509::from_pem(im.as_bytes()) {
            Ok(ic) => {
                if is_weak_sig(&ic) || is_weak_rsa(&ic) {
                    return (false, Some("weak_algorithm".to_string()));
                }
                if chain.push(ic).is_err() {
                    return (false, Some("invalid_chain".to_string()));
                }
            }
            Err(_) => return (false, Some("invalid_chain".to_string())),
        }
    }

    let store = store_builder.build();
    let mut ctx = match X509StoreContext::new() {
        Ok(c) => c,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    match ctx.init(&store, cert, &chain, |c| {
        let ok = c.verify_cert()?;
        if ok {
            return Ok((true, None));
        }
        let code = c.error().as_raw();
        let reason = match code {
            10 => "expired",
            9 => "not_yet_valid",
            18 | 19 | 20 => "unknown_root",
            _ => "invalid_chain",
        };
        Ok((false, Some(reason.to_string())))
    }) {
        Ok(res) => res,
        Err(_) => (false, Some("invalid_chain".to_string())),
    }
}

fn is_weak_sig(cert: &X509Ref) -> bool {
    matches!(
        cert.signature_algorithm().object().nid(),
        Nid::MD2WITHRSAENCRYPTION
            | Nid::MD5WITHRSAENCRYPTION
            | Nid::SHA1WITHRSAENCRYPTION
            | Nid::ECDSA_WITH_SHA1
            | Nid::DSAWITHSHA1
    )
}

fn is_weak_rsa(cert: &X509Ref) -> bool {
    if let Ok(pkey) = cert.public_key() {
        if let Ok(rsa) = pkey.rsa() {
            return rsa.size() * 8 < 2048;
        }
    }
    false
}

fn matches_purpose(text: &str, purpose: Purpose) -> bool {
    let purposes = extract_purposes(text);
    match purpose {
        Purpose::Any => true,
        Purpose::Signing => purposes
            .iter()
            .any(|p| p == "digitalSignature" || p == "contentCommitment"),
        Purpose::ClientAuth => {
            purposes.iter().any(|p| p == "digitalSignature")
                && purposes.iter().any(|p| p == "clientAuth")
        }
    }
}

fn extract_purposes(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    if text.contains("Digital Signature") {
        out.push("digitalSignature".to_string());
    }
    if text.contains("Non Repudiation") || text.contains("Content Commitment") {
        out.push("contentCommitment".to_string());
    }
    if text.contains("TLS Web Client Authentication") {
        out.push("clientAuth".to_string());
    }
    out
}

fn extract_icp_holder(text: &str) -> (String, Option<String>, Option<String>) {
    let mut cpf = None;
    let mut cnpj = None;
    for line in text.lines() {
        let trimmed = line.trim();
        for oid in ["2.16.76.1.3.1", "2.16.76.1.3.4"] {
            if let Some(rest) = trimmed.split(oid).nth(1) {
                let val = rest.trim_start_matches([':', ' ', ';']).trim();
                if val.len() >= 19 {
                    let cand = &val[8..19];
                    if cand.bytes().all(|b| b.is_ascii_digit()) {
                        cpf = Some(cand.to_string());
                    }
                }
            }
        }
        if let Some(rest) = trimmed.split("2.16.76.1.3.3").nth(1) {
            let up = rest
                .trim_start_matches([':', ' ', ';'])
                .trim()
                .to_ascii_uppercase();
            if is_alnum_cnpj(&up) {
                cnpj = Some(up);
            }
        }
    }
    if cnpj.is_some() {
        ("eCNPJ".to_string(), cpf, cnpj)
    } else if cpf.is_some() {
        ("eCPF".to_string(), cpf, None)
    } else {
        ("other".to_string(), None, None)
    }
}

fn is_alnum_cnpj(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 14
        && b[..12]
            .iter()
            .all(|c| c.is_ascii_digit() || c.is_ascii_uppercase())
        && b[12..].iter().all(u8::is_ascii_digit)
}

fn format_name(name: &openssl::x509::X509NameRef) -> String {
    name.entries()
        .filter_map(|e| {
            let k = e.object().nid().short_name().ok()?;
            let v = e.data().to_string().ok()?;
            Some(format!("{k}={v}"))
        })
        .collect::<Vec<_>>()
        .join(", ")
}

fn parse_iso_date_utc(s: &str) -> Result<i64, Error> {
    let err = || Error {
        kind: "invalid_argument",
        function: "icpCertificate.inspect",
        message: "now must be YYYY-MM-DD".to_string(),
        rule: "C-SIG-10",
        field: Some("now"),
    };
    let parts: Vec<&str> = s.split('-').collect();
    if parts.len() != 3 || parts[0].len() != 4 || parts[1].len() != 2 || parts[2].len() != 2 {
        return Err(err());
    }
    let y: i64 = parts[0].parse().map_err(|_| err())?;
    let m: i64 = parts[1].parse().map_err(|_| err())?;
    let d: i64 = parts[2].parse().map_err(|_| err())?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return Err(err());
    }
    // Howard Hinnant's civil-from-days formula (UTC midnight).
    let y_adj = if m <= 2 { y - 1 } else { y };
    let era = y_adj.div_euclid(400);
    let yoe = y_adj - era * 400;
    let m_adj = if m > 2 { m - 3 } else { m + 9 };
    let doy = (153 * m_adj + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    Ok(days * 86_400)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::Command;

    fn make_chain(
        not_before: &str,
        not_after: &str,
        ku: &str,
        eku: Option<&str>,
    ) -> (String, String) {
        let dir =
            std::env::temp_dir().join(format!("rs_icp_{}_{}", std::process::id(), not_before));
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
                    "3650"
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
                    "/CN=TEST-ONLY Holder"
                ])
                .status()
                .unwrap()
                .success()
        );
        let mut ext = format!("keyUsage = critical, {ku}\n");
        if let Some(e) = eku {
            ext.push_str(&format!("extendedKeyUsage = {e}\n"));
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
                    not_after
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
    fn valid_expired_unknown_and_wrong_purpose() {
        let (ca, leaf) = make_chain(
            "20260101000000Z",
            "20280101000000Z",
            "digitalSignature",
            None,
        );
        let ok = inspect(
            &leaf,
            &Options {
                roots_pem: vec![ca.clone()],
                now: Some("2027-06-01".to_string()),
                purpose: Some(Purpose::Signing),
                ..Default::default()
            },
        )
        .unwrap();
        assert!(ok.chain_valid);
        assert_eq!(ok.status, "chain_ok_revocation_unchecked");
        assert_eq!(ok.revocation, "not_checked");

        let expired = inspect(
            &leaf,
            &Options {
                roots_pem: vec![ca.clone()],
                now: Some("2029-06-01".to_string()),
                ..Default::default()
            },
        )
        .unwrap();
        assert!(!expired.chain_valid);
        assert_eq!(expired.failure_reason.as_deref(), Some("expired"));

        let wrong = inspect(
            &leaf,
            &Options {
                roots_pem: vec![ca],
                now: Some("2027-06-01".to_string()),
                purpose: Some(Purpose::ClientAuth),
                ..Default::default()
            },
        )
        .unwrap();
        assert!(!wrong.chain_valid);
        assert_eq!(wrong.failure_reason.as_deref(), Some("wrong_purpose"));

        let unknown = inspect(
            &leaf,
            &Options {
                now: Some("2027-06-01".to_string()),
                ..Default::default()
            },
        )
        .unwrap();
        assert!(!unknown.chain_valid);
        assert_eq!(unknown.failure_reason.as_deref(), Some("unknown_root"));

        assert!(inspect("not-a-pem", &Options::default()).is_err());
    }
}
