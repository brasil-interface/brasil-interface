//! Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates.
//! Uses `openssl` (`X509StoreContext`) for RFC 5280 path validation and `x509-cert` (RustCrypto)
//! for parsed DER extension/attribute reading (never printed text). Kept out of `brasili` CLI (DEC-601).

pub mod roots;

use openssl::nid::Nid;
use openssl::stack::Stack;
use openssl::x509::store::X509StoreBuilder;
use openssl::x509::verify::X509VerifyParam;
use openssl::x509::{X509, X509Ref, X509StoreContext};
use x509_cert::Certificate as ParsedCert;
use x509_cert::der::Decode;
use x509_cert::der::asn1::{
    Ia5StringRef, ObjectIdentifier, OctetStringRef, PrintableStringRef, Utf8StringRef,
};
use x509_cert::ext::pkix::name::GeneralName;
use x509_cert::ext::pkix::{ExtendedKeyUsage, KeyUsage, KeyUsages, SubjectAltName};

const OID_SAN: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.17");
const OID_KU: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.15");
const OID_EKU: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.37");
const OID_CLIENT_AUTH: ObjectIdentifier = ObjectIdentifier::new_unwrap("1.3.6.1.5.5.7.3.2");
const OID_ICP_CPF: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.16.76.1.3.1");
const OID_ICP_CNPJ: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.16.76.1.3.3");
const OID_ICP_CPF_RESP: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.16.76.1.3.4");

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
        return Err(invalid_pem_err());
    }
    let cert = X509::from_pem(cert_pem.as_bytes()).map_err(|_| invalid_pem_err())?;
    let der = cert.to_der().map_err(|_| invalid_pem_err())?;
    let parsed = ParsedCert::from_der(&der).map_err(|_| invalid_pem_err())?;

    let (kind, cpf, cnpj) = extract_icp_holder(&parsed);
    let purposes = extract_purposes(&parsed);
    let (chain_valid, failure_reason) = verify_chain(&cert, &purposes, opts, check_epoch, purpose);

    let nb = parsed.tbs_certificate.validity.not_before.to_date_time();
    let na = parsed.tbs_certificate.validity.not_after.to_date_time();

    Ok(Info {
        kind,
        cpf,
        cnpj,
        subject: parsed.tbs_certificate.subject.to_string(),
        issuer: parsed.tbs_certificate.issuer.to_string(),
        serial_number: cert
            .serial_number()
            .to_bn()
            .and_then(|b| b.to_hex_str())
            .map(|s| s.to_lowercase())
            .unwrap_or_default(),
        valid_from: format!("{:04}-{:02}-{:02}", nb.year(), nb.month(), nb.day()),
        valid_until: format!("{:04}-{:02}-{:02}", na.year(), na.month(), na.day()),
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

fn invalid_pem_err() -> Error {
    Error {
        kind: "invalid_input",
        function: "icpCertificate.inspect",
        message: "invalid PEM certificate".to_string(),
        rule: "icpCertificate.R1",
        field: None,
    }
}

fn verify_chain(
    cert: &X509,
    purposes: &[String],
    opts: &Options,
    check_epoch: Option<i64>,
    purpose: Purpose,
) -> (bool, Option<String>) {
    if is_weak_sig(cert) || is_weak_rsa(cert) {
        return (false, Some("weak_algorithm".to_string()));
    }
    if !matches_purpose(purposes, purpose) {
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
        if let Ok(rc) = X509::from_pem(r.as_bytes()) {
            let _ = store_builder.add_cert(rc);
        }
    }

    let mut chain = match Stack::new() {
        Ok(s) => s,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    // Skip unreadable extra intermediates so an unrelated bad extra cert never breaks a valid chain.
    for im in &opts.intermediates_pem {
        if let Ok(ic) = X509::from_pem(im.as_bytes()) {
            let _ = chain.push(ic);
        }
    }

    let store = store_builder.build();
    let mut ctx = match X509StoreContext::new() {
        Ok(c) => c,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    match ctx.init(&store, cert, &chain, |c| {
        if !c.verify_cert()? {
            let code = c.error().as_raw();
            let reason = match code {
                10 => "expired",
                9 => "not_yet_valid",
                18 | 19 | 20 => "unknown_root",
                _ => "invalid_chain",
            };
            return Ok((false, Some(reason.to_string())));
        }
        if let Some(built) = c.chain() {
            let len = built.len();
            for (idx, item) in built.iter().enumerate() {
                let is_root = idx + 1 == len;
                if (!is_root && is_weak_sig(item)) || is_weak_rsa(item) {
                    return Ok((false, Some("weak_algorithm".to_string())));
                }
            }
        }
        Ok((true, None))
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

fn matches_purpose(purposes: &[String], purpose: Purpose) -> bool {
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

fn extract_purposes(parsed: &ParsedCert) -> Vec<String> {
    let mut out = Vec::new();
    if let Some(exts) = &parsed.tbs_certificate.extensions {
        for ext in exts {
            if ext.extn_id == OID_KU {
                if let Ok(ku) = KeyUsage::from_der(ext.extn_value.as_bytes()) {
                    if ku.0.contains(KeyUsages::DigitalSignature) {
                        out.push("digitalSignature".to_string());
                    }
                    if ku.0.contains(KeyUsages::NonRepudiation) {
                        out.push("contentCommitment".to_string());
                    }
                }
            } else if ext.extn_id == OID_EKU {
                if let Ok(eku) = ExtendedKeyUsage::from_der(ext.extn_value.as_bytes()) {
                    if eku.0.contains(&OID_CLIENT_AUTH) {
                        out.push("clientAuth".to_string());
                    }
                }
            }
        }
    }
    out
}

fn extract_icp_holder(parsed: &ParsedCert) -> (String, Option<String>, Option<String>) {
    let mut cpf_pf: Option<String> = None;
    let mut cpf_resp: Option<String> = None;
    let mut cnpj: Option<String> = None;
    if let Some(exts) = &parsed.tbs_certificate.extensions {
        for ext in exts {
            if ext.extn_id != OID_SAN {
                continue;
            }
            let Ok(san) = SubjectAltName::from_der(ext.extn_value.as_bytes()) else {
                continue;
            };
            for name in &san.0 {
                let GeneralName::OtherName(other) = name else {
                    continue;
                };
                let Some(val) = decode_any_string(&other.value) else {
                    continue;
                };
                if other.type_id == OID_ICP_CPF {
                    if let Some(cand) = val.get(8..19) {
                        if cand.bytes().all(|b| b.is_ascii_digit()) {
                            cpf_pf = Some(cand.to_string());
                        }
                    }
                } else if other.type_id == OID_ICP_CPF_RESP {
                    if let Some(cand) = val.get(8..19) {
                        if cand.bytes().all(|b| b.is_ascii_digit()) {
                            cpf_resp = Some(cand.to_string());
                        }
                    }
                } else if other.type_id == OID_ICP_CNPJ {
                    let up = val.to_ascii_uppercase();
                    if is_alnum_cnpj(&up) {
                        cnpj = Some(up);
                    }
                }
            }
        }
    }
    let cpf = cpf_pf.or(cpf_resp);
    if cnpj.is_some() {
        ("eCNPJ".to_string(), cpf, cnpj)
    } else if cpf.is_some() {
        ("eCPF".to_string(), cpf, None)
    } else {
        ("other".to_string(), None, None)
    }
}

fn decode_any_string(any: &x509_cert::der::Any) -> Option<String> {
    if let Ok(s) = any.decode_as::<Utf8StringRef<'_>>() {
        return Some(s.as_str().trim().to_string());
    }
    if let Ok(s) = any.decode_as::<PrintableStringRef<'_>>() {
        return Some(s.as_str().trim().to_string());
    }
    if let Ok(s) = any.decode_as::<Ia5StringRef<'_>>() {
        return Some(s.as_str().trim().to_string());
    }
    if let Ok(s) = any.decode_as::<OctetStringRef<'_>>() {
        return Some(String::from_utf8_lossy(s.as_bytes()).trim().to_string());
    }
    None
}

fn is_alnum_cnpj(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 14
        && b[..12]
            .iter()
            .all(|c| c.is_ascii_digit() || c.is_ascii_uppercase())
        && b[12..].iter().all(u8::is_ascii_digit)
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
    if !(1..=12).contains(&m) || d < 1 || d > days_in_month(y, m) {
        return Err(err());
    }
    let y_adj = if m <= 2 { y - 1 } else { y };
    let era = y_adj.div_euclid(400);
    let yoe = y_adj - era * 400;
    let m_adj = if m > 2 { m - 3 } else { m + 9 };
    let doy = (153 * m_adj + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    Ok(days * 86_400)
}

fn days_in_month(y: i64, m: i64) -> i64 {
    match m {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => {
            if (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 {
                29
            } else {
                28
            }
        }
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::Command;

    fn make_chain(
        subj: &str,
        not_before: &str,
        not_after: &str,
        ku: &str,
        eku: Option<&str>,
        san: Option<&str>,
    ) -> (String, String) {
        let dir =
            std::env::temp_dir().join(format!("rs_icp_{}_{}", std::process::id(), subj.len()));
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
                    subj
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
                }
            )
            .is_err()
        );
    }
}
