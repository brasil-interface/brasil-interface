//! Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates.
//! Uses `openssl` (`X509StoreContext`) for RFC 5280 path validation and `x509-cert` (RustCrypto)
//! for parsed DER extension/attribute reading (never printed text). Kept out of `brasili` CLI (DEC-601).

mod algorithms;
pub mod cms_sign;
mod pfx_limits;
pub mod roots;
mod subject_name;

use std::collections::HashSet;

use openssl::stack::Stack;
use openssl::x509::store::X509StoreBuilder;
use openssl::x509::verify::{X509VerifyFlags, X509VerifyParam};
use openssl::x509::{X509, X509Ref, X509StoreContext};
use x509_cert::Certificate as ParsedCert;
use x509_cert::der::asn1::{AnyRef, ObjectIdentifier};
use x509_cert::der::{Decode, Header, Reader, SliceReader, Tag, TagNumber, Tagged};
use x509_cert::ext::pkix::name::DistributionPointName;
use x509_cert::ext::pkix::{
    BasicConstraints, CrlDistributionPoints, ExtendedKeyUsage, KeyUsage, KeyUsages,
};

const OID_SAN: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.17");
const OID_KU: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.15");
const OID_EKU: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.37");
const OID_POLICIES: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.32");
const OID_CRL_POINTS: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.31");
const OID_BC: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.19");
const OID_SERVER_AUTH: ObjectIdentifier = ObjectIdentifier::new_unwrap("1.3.6.1.5.5.7.3.1");
const OID_CLIENT_AUTH: ObjectIdentifier = ObjectIdentifier::new_unwrap("1.3.6.1.5.5.7.3.2");
const OID_ICP_CPF: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.16.76.1.3.1");
const OID_ICP_CNPJ: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.16.76.1.3.3");
const OID_ICP_CPF_RESP: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.16.76.1.3.4");

/// icpCertificate.R3: the most CA certificates allowed between the certificate and the root.
const MAX_CHAIN_CAS: i32 = 3;
/// icpCertificate.R1: the longest PEM text that is read.
const MAX_PEM_CHARS: usize = 65_536;
const PEM_BEGIN: &str = "-----BEGIN CERTIFICATE-----";
const PEM_END: &str = "-----END CERTIFICATE-----";
/// icpCertificate.R1: the most entries of `intermediates_pem`, and the most characters they can have together.
const MAX_INTERMEDIATES: usize = 128;
const MAX_INTERMEDIATES_CHARS: usize = 524_288;
/// The tag of an otherName in a SAN, and of the value in it: a constructed [0].
const TAG_0: Tag = Tag::ContextSpecific {
    constructed: true,
    number: TagNumber::N0,
};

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
    let chars = |pem: &String| pem.chars().count();
    if opts.intermediates_pem.len() > MAX_INTERMEDIATES
        || opts.intermediates_pem.iter().map(chars).sum::<usize>() > MAX_INTERMEDIATES_CHARS
    {
        return Err(Error {
            kind: "invalid_argument",
            function: "icpCertificate.inspect",
            message: "intermediates_pem too long".to_string(),
            rule: "icpCertificate.R1",
            field: Some("intermediatesPem"),
        });
    }

    let (cert, der, parsed) = read_cert(cert_pem).ok_or_else(invalid_pem_err)?;
    let allowed = algorithms::read(&der).map_err(|_| invalid_pem_err())?;

    let (kind, cpf, cnpj) = extract_icp_holder(&parsed);
    let purposes = extract_purposes(&parsed);
    let (chain_valid, failure_reason) = if !allowed.signature || !allowed.key {
        (false, Some("weak_algorithm".to_string()))
    } else if purpose == Purpose::Signing && is_ca_or_website(&parsed) {
        (false, Some("wrong_purpose".to_string()))
    } else {
        verify_chain(&cert, &purposes, opts, check_epoch, purpose)
    };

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

/// The bytes of the first certificate of a text.
fn read_pem(pem: &str) -> Option<Vec<u8>> {
    if pem.chars().count() > MAX_PEM_CHARS {
        return None;
    }
    // Only the first block is read (icpCertificate.R1).
    let block = &pem[pem.find("-----BEGIN ")?..];
    let end = block.find(PEM_END)? + PEM_END.len();
    let block = &block[..end];
    if !block.starts_with(PEM_BEGIN) || block.rfind("-----BEGIN ") != Some(0) {
        return None;
    }
    let text = block.strip_prefix(PEM_BEGIN)?.strip_suffix(PEM_END)?;
    let text: String = text.split_ascii_whitespace().collect();
    openssl::base64::decode_block(&text).ok()
}

/// Whether the certificate has a CRL address that is relative to the name of its issuer, or one that cannot be read
/// (icpCertificate.R1). Older versions of OpenSSL copy that name once for each, so 38 kB take seconds and hundreds of
/// megabytes (CVE-2026-35189). ICP-Brasil uses only full addresses.
fn has_relative_crl_name(cert: &ParsedCert) -> bool {
    let mut extensions = cert.tbs_certificate.extensions.iter().flatten();
    extensions.any(|ext| {
        ext.extn_id == OID_CRL_POINTS
            && !CrlDistributionPoints::from_der(ext.extn_value.as_bytes()).is_ok_and(|points| {
                points.0.iter().all(|point| {
                    !matches!(
                        point.distribution_point,
                        Some(DistributionPointName::NameRelativeToCRLIssuer(_))
                    )
                })
            })
    })
}

/// OpenSSL reads some fields only when they are used, and takes an extension it does not know twice.
fn read_cert(pem: &str) -> Option<(X509, Vec<u8>, ParsedCert)> {
    let der = read_pem(pem)?;
    let parsed = ParsedCert::from_der(&der).ok()?;
    if has_relative_crl_name(&parsed) {
        return None;
    }
    let cert = X509::from_der(&der).ok()?;
    let mut seen = HashSet::new();
    let mut extensions = parsed.tbs_certificate.extensions.iter().flatten();
    let unique = extensions.all(|ext| seen.insert(ext.extn_id));
    unique.then_some((cert, der, parsed))
}

/// An intermediate that cannot be read, or with an algorithm outside the list of icpCertificate.R3, is left out. OpenSSL
/// fails the whole chain on policies it cannot read, also when a good copy of the CA is next to that one.
fn read_intermediate(pem: &str) -> Option<X509> {
    let (cert, der, parsed) = read_cert(pem)?;
    let allowed = algorithms::read(&der).ok()?;
    let mut extensions = parsed.tbs_certificate.extensions.iter().flatten();
    let bad_policies = extensions.any(|ext| {
        ext.extn_id == OID_POLICIES
            && !AnyRef::from_der(ext.extn_value.as_bytes())
                .is_ok_and(|value| value.tag() == Tag::Sequence)
    });
    (allowed.signature && allowed.key && !bad_policies).then_some(cert)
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
    if !matches_purpose(purposes, purpose) {
        return (false, Some("wrong_purpose".to_string()));
    }

    let mut store_builder = match X509StoreBuilder::new() {
        Ok(b) => b,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    let mut param = match X509VerifyParam::new() {
        Ok(p) => p,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    param.set_depth(MAX_CHAIN_CAS);
    if param.set_flags(X509VerifyFlags::POLICY_CHECK).is_err() {
        return (false, Some("invalid_chain".to_string()));
    }
    if let Some(epoch) = check_epoch {
        param.set_time(epoch);
    }
    if store_builder.set_param(&param).is_err() {
        return (false, Some("invalid_chain".to_string()));
    }

    let roots_src: Vec<&str> = if opts.roots_pem.is_empty() {
        roots::DEFAULT_ROOTS_PEM.to_vec()
    } else {
        opts.roots_pem.iter().map(String::as_str).collect()
    };
    let read_root = |pem| read_cert(pem).map(|(root, _, _)| root);
    let Some(roots) = roots_src
        .into_iter()
        .map(read_root)
        .collect::<Option<Vec<X509>>>()
    else {
        return (false, Some("invalid_chain".to_string()));
    };
    for root in &roots {
        let _ = store_builder.add_cert(root.clone());
    }

    let mut chain = match Stack::new() {
        Ok(s) => s,
        Err(_) => return (false, Some("invalid_chain".to_string())),
    };
    // Skip unreadable extra intermediates so an unrelated bad extra cert never breaks a valid chain.
    for im in &opts.intermediates_pem {
        if let Some(ic) = read_intermediate(im) {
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
                18..=20 | 22 => "unknown_root", // 22: the chain is longer than the depth
                _ => "invalid_chain",
            };
            return Ok((false, Some(reason.to_string())));
        }
        let built: Vec<&X509Ref> = c.chain().into_iter().flatten().collect();
        // Both ends are compared byte by byte, whatever the library says.
        let (Some(first), Some(last)) = (built.first(), built.last()) else {
            return Ok((false, Some("unknown_root".to_string())));
        };
        let last_der = last.to_der()?;
        if first.to_der()? != cert.to_der()?
            || !roots
                .iter()
                .any(|r| r.to_der().is_ok_and(|der| der == last_der))
        {
            return Ok((false, Some("unknown_root".to_string())));
        }
        // The certificate and the CAs were checked before the search. The signature of the root is not checked.
        if !algorithms::read(&last_der).is_ok_and(|root| root.key) {
            return Ok((false, Some("weak_algorithm".to_string())));
        }
        Ok((true, None))
    }) {
        Ok(res) => res,
        Err(_) => (false, Some("invalid_chain".to_string())),
    }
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

/// The certificates that icpCertificate.R5 keeps out of signing. An extension that cannot be read counts as one.
fn is_ca_or_website(parsed: &ParsedCert) -> bool {
    let mut extensions = parsed.tbs_certificate.extensions.iter().flatten();
    extensions.any(|ext| match ext.extn_id {
        OID_BC => !BasicConstraints::from_der(ext.extn_value.as_bytes()).is_ok_and(|bc| !bc.ca),
        OID_EKU => !ExtendedKeyUsage::from_der(ext.extn_value.as_bytes())
            .is_ok_and(|eku| !eku.0.contains(&OID_SERVER_AUTH)),
        _ => false,
    })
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
            } else if ext.extn_id == OID_EKU
                && let Ok(eku) = ExtendedKeyUsage::from_der(ext.extn_value.as_bytes())
                && eku.0.contains(&OID_CLIENT_AUTH)
            {
                out.push("clientAuth".to_string());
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
            for (oid, val) in other_names(ext.extn_value.as_bytes()).unwrap_or_default() {
                if oid == OID_ICP_CPF {
                    cpf_pf = cpf_in(val).or(cpf_pf);
                } else if oid == OID_ICP_CPF_RESP {
                    cpf_resp = cpf_in(val).or(cpf_resp);
                } else if oid == OID_ICP_CNPJ {
                    cnpj = cnpj_in(val).or(cnpj);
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

/// The OID and the content of each otherName with a value of a type R2 allows. Read one by one, because
/// `SubjectAltName` fails as a whole on a type `der` does not know (GeneralString, UniversalString).
fn other_names(san: &[u8]) -> x509_cert::der::Result<Vec<(ObjectIdentifier, &[u8])>> {
    let mut found = Vec::new();
    let names = AnyRef::from_der(san)?;
    names.tag().assert_eq(Tag::Sequence)?;
    let mut names = SliceReader::new(names.value())?;
    while !names.is_finished() {
        let header = Header::decode(&mut names)?;
        let name = names.read_slice(header.length)?;
        if header.tag == TAG_0
            && let Ok((oid, value)) = other_name(name)
            && matches!(
                value.tag(),
                Tag::OctetString | Tag::PrintableString | Tag::Utf8String | Tag::Ia5String
            )
        {
            found.push((oid, value.value()));
        }
    }
    Ok(found)
}

fn other_name(name: &[u8]) -> x509_cert::der::Result<(ObjectIdentifier, AnyRef<'_>)> {
    let mut name = SliceReader::new(name)?;
    let oid = ObjectIdentifier::decode(&mut name)?;
    let header = Header::decode(&mut name)?;
    header.tag.assert_eq(TAG_0)?;
    let value = AnyRef::from_der(name.read_slice(header.length)?)?;
    Ok((oid, value))
}

/// Drops the spaces around a value, and no other character (icpCertificate.R2).
fn trim_spaces(value: &[u8]) -> &[u8] {
    let start = value.iter().take_while(|b| **b == b' ').count();
    let end = value.iter().rev().take_while(|b| **b == b' ').count();
    value.get(start..value.len() - end).unwrap_or_default()
}

/// Positions 8 to 19. The ones before are printable ASCII, so another character never shifts the digits.
fn cpf_in(value: &[u8]) -> Option<String> {
    let (before, cpf) = trim_spaces(value).get(..19)?.split_at(8);
    let printable = before.iter().all(|b| (b' '..=b'~').contains(b));
    (printable && cpf.iter().all(u8::is_ascii_digit))
        .then(|| String::from_utf8_lossy(cpf).into_owned())
}

fn cnpj_in(value: &[u8]) -> Option<String> {
    let cnpj = trim_spaces(value);
    let shape = cnpj.len() == 14
        && cnpj[..12].iter().all(u8::is_ascii_alphanumeric)
        && cnpj[12..].iter().all(u8::is_ascii_digit);
    shape.then(|| String::from_utf8_lossy(cnpj).to_ascii_uppercase())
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
    if parts.len() != 3
        || parts[0].len() != 4
        || parts[1].len() != 2
        || parts[2].len() != 2
        || !parts.iter().all(|p| p.bytes().all(|b| b.is_ascii_digit()))
    {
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
