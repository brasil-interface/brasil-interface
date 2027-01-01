use openssl::cms::{CMSOptions, CmsContentInfo};
use openssl::error::ErrorStack;
use openssl::pkcs12::{ParsedPkcs12_2, Pkcs12, Pkcs12Ref};
use openssl::pkey::Id;
use openssl::provider::Provider;
use openssl::stack::Stack;
use openssl::x509::X509;
use x509_cert::Certificate;
use x509_cert::der::Decode;

use crate::crl_names::has_relative_crl_name;
use crate::{Error, pfx_limits, subject_name};

pub const MAX_PFX_BYTES: usize = 262_144;
pub const MAX_PASSWORD_BYTES: usize = 1_024;

const OLD_FORMAT: &str = "this .pfx uses an old encryption format that this OpenSSL cannot open; convert it with: \
openssl pkcs12 -legacy -in old.pfx -nodes | openssl pkcs12 -export -out new.pfx";

#[derive(Clone)]
pub struct CmsSignInput<'a> {
    pub content: &'a [u8],
    pub pfx: &'a [u8],
    pub password: &'a str,
    pub hash_algorithm: &'a str,
}

impl std::fmt::Debug for CmsSignInput<'_> {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("CmsSignInput")
            .field("content_len", &self.content.len())
            .field("pfx", &"<redacted>")
            .field("password", &"<redacted>")
            .field("hash_algorithm", &self.hash_algorithm)
            .finish()
    }
}

#[derive(Debug, Clone)]
pub struct CmsSignResult {
    pub signature: Vec<u8>,
    pub format: &'static str,
    pub hash_algorithm: String,
    pub signer_subject: String,
    pub signer_serial_number: String,
}

/// Signs the content with an A1 .pfx and returns a detached CMS signature in DER.
///
/// It signs with an expired certificate too, and does not check revocation (cmsSign.R6). Check the
/// certificate first with [`crate::inspect`]. It takes the certificate as PEM:
/// `openssl pkcs12 -in a1.pfx -clcerts -nokeys -out cert.pem`
///
/// ```no_run
/// use brasil_interface_crypto::{Options, Purpose, cms_sign, inspect};
///
/// # fn main() -> Result<(), Box<dyn std::error::Error>> {
/// # let (content, password) = (b"document", "password");
/// let options = Options {
///     intermediates_pem: vec![std::fs::read_to_string("intermediate.pem")?],
///     purpose: Some(Purpose::Signing),
///     ..Options::default()
/// };
/// let info = inspect(&std::fs::read_to_string("cert.pem")?, &options).map_err(|e| e.message)?;
/// if !info.chain_valid {
///     return Err(info.failure_reason.unwrap_or_default().into()); // such as "expired"
/// }
/// let signed = cms_sign::sign(&cms_sign::CmsSignInput {
///     content,
///     pfx: &std::fs::read("a1.pfx")?,
///     password,
///     hash_algorithm: "",
/// })
/// .map_err(|e| e.message)?;
/// # Ok(())
/// # }
/// ```
pub fn sign(input: &CmsSignInput<'_>) -> Result<CmsSignResult, Error> {
    if input.content.is_empty() {
        return Err(Error {
            kind: "invalid_input",
            function: "cmsSign.sign",
            field: Some("content"),
            rule: "cmsSign.R1",
            message: "content must not be empty".to_string(),
        });
    }
    if input.pfx.is_empty() {
        return Err(Error {
            kind: "invalid_input",
            function: "cmsSign.sign",
            field: Some("pfx"),
            rule: "cmsSign.R1",
            message: "pfx must not be empty".to_string(),
        });
    }
    if input.pfx.len() > MAX_PFX_BYTES {
        return Err(Error {
            kind: "invalid_input",
            function: "cmsSign.sign",
            field: Some("pfx"),
            rule: "cmsSign.R1",
            message: "pfx exceeds maximum size".to_string(),
        });
    }
    if input.password.len() > MAX_PASSWORD_BYTES {
        return Err(Error {
            kind: "invalid_argument",
            function: "cmsSign.sign",
            field: Some("password"),
            rule: "cmsSign.R1",
            message: "password exceeds maximum size".to_string(),
        });
    }
    // The openssl crate panics on it, and the panic prints the password.
    if input.password.contains('\0') {
        return Err(Error {
            kind: "invalid_argument",
            function: "cmsSign.sign",
            field: Some("password"),
            rule: "cmsSign.R1",
            message: "password must not have a NUL character".to_string(),
        });
    }
    let hash_alg = if input.hash_algorithm.is_empty() {
        "SHA-256"
    } else {
        input.hash_algorithm
    };
    if hash_alg != "SHA-256" {
        return Err(Error {
            kind: "invalid_argument",
            function: "cmsSign.sign",
            field: Some("hashAlgorithm"),
            rule: "cmsSign.R4",
            message:
                "unsupported hash algorithm (Rust openssl CmsContentInfo::sign supports SHA-256)"
                    .to_string(),
        });
    }

    if pfx_limits::within(input.pfx) != Some(true) {
        return Err(Error {
            kind: "invalid_input",
            function: "cmsSign.sign",
            field: Some("pfx"),
            rule: "cmsSign.R2",
            message: "PKCS#12 is malformed, has two private keys or asks for too many iterations"
                .to_string(),
        });
    }
    let pkcs12 = Pkcs12::from_der(input.pfx).map_err(|_| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R2",
        message: "failed to open PKCS#12 container".to_string(),
    })?;

    let parsed = open_pkcs12(&pkcs12, input.password)?;
    let mut in_file = parsed.cert.iter().map(|cert| cert.to_der());
    let mut others = parsed.ca.iter().flatten().map(|cert| cert.to_der());
    let refused = |der: Result<Vec<u8>, ErrorStack>| {
        !der.is_ok_and(|der| Certificate::from_der(&der).is_ok_and(|c| !has_relative_crl_name(&c)))
    };
    if in_file.any(refused) || others.any(refused) {
        return Err(Error {
            kind: "invalid_input",
            function: "cmsSign.sign",
            field: Some("pfx"),
            rule: "cmsSign.R2",
            message: "PKCS#12 has a certificate that cannot be read".to_string(),
        });
    }

    let pkey = parsed.pkey.ok_or_else(|| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R2",
        message: "PKCS#12 missing private key".to_string(),
    })?;
    let cert = parsed.cert.ok_or_else(|| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R2",
        message: "PKCS#12 missing certificate".to_string(),
    })?;

    let rsa = pkey.rsa().map_err(|_| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R3",
        message: "signing key must be RSA >= 2048 bits".to_string(),
    })?;
    // An RSA-PSS key can force a hash and a padding that the result would not tell.
    let plain = cert.public_key().is_ok_and(|key| key.id() == Id::RSA) && pkey.id() == Id::RSA;
    if !plain || rsa.n().num_bits() < 2048 {
        return Err(Error {
            kind: "invalid_input",
            function: "cmsSign.sign",
            field: Some("pfx"),
            rule: "cmsSign.R3",
            message: "signing key must be RSA >= 2048 bits".to_string(),
        });
    }

    let mut certs = Stack::<X509>::new().map_err(|_| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R5",
        message: "failed to allocate certificate stack".to_string(),
    })?;
    if let Some(ca) = parsed.ca {
        for c in ca {
            certs.push(c).map_err(|_| Error {
                kind: "invalid_input",
                function: "cmsSign.sign",
                field: Some("pfx"),
                rule: "cmsSign.R5",
                message: "failed to add CA certificate to stack".to_string(),
            })?;
        }
    }

    let flags = CMSOptions::DETACHED | CMSOptions::BINARY;
    let mut cms = CmsContentInfo::sign(
        Some(&cert),
        Some(&pkey),
        Some(&certs),
        Some(input.content),
        flags,
    )
    .map_err(|_| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R2",
        message: "failed to sign CMS payload".to_string(),
    })?;
    // A damaged key signs too, and nobody can check that signature.
    cms.verify(
        None,
        None,
        Some(input.content),
        None,
        flags | CMSOptions::NO_SIGNER_CERT_VERIFY,
    )
    .map_err(|_| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R2",
        message: "failed to sign CMS payload".to_string(),
    })?;

    let der = cms.to_der().map_err(|_| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R5",
        message: "failed to encode CMS DER".to_string(),
    })?;

    let subject = cert
        .subject_name()
        .to_der()
        .ok()
        .and_then(|der| subject_name::format(&der).ok())
        .ok_or_else(|| Error {
            kind: "invalid_input",
            function: "cmsSign.sign",
            field: Some("pfx"),
            rule: "cmsSign.R5",
            message: "certificate subject is malformed".to_string(),
        })?;

    let serial = cert
        .serial_number()
        .to_bn()
        .ok()
        .and_then(|bn| bn.to_hex_str().ok())
        .map(|s| s.to_lowercase().trim_start_matches('0').to_string())
        .unwrap_or_default();

    Ok(CmsSignResult {
        signature: der,
        format: "cms_detached_der",
        hash_algorithm: hash_alg.to_string(),
        signer_subject: subject,
        signer_serial_number: if serial.is_empty() {
            "0".to_string()
        } else {
            serial
        },
    })
}

fn is_unsupported(stack: &ErrorStack) -> bool {
    stack
        .errors()
        .iter()
        .any(|e| e.reason() == Some("unsupported"))
}

/// Opens the container. OpenSSL 3 keeps RC2, used by old .pfx files, in its "legacy" provider: it is
/// loaded only for such a file, after the password was checked, and unloaded right after.
fn open_pkcs12(pkcs12: &Pkcs12Ref, password: &str) -> Result<ParsedPkcs12_2, Error> {
    let fail = |message: &str| Error {
        kind: "invalid_input",
        function: "cmsSign.sign",
        field: Some("pfx"),
        rule: "cmsSign.R2",
        message: message.to_string(),
    };
    let stack = match pkcs12.parse2(password) {
        Ok(parsed) => return Ok(parsed),
        Err(stack) => stack,
    };
    if !is_unsupported(&stack) {
        return Err(fail("failed to open PKCS#12 container"));
    }
    let _legacy = Provider::try_load(None, "legacy", true).map_err(|_| fail(OLD_FORMAT))?;
    pkcs12.parse2(password).map_err(|stack| {
        fail(if is_unsupported(&stack) {
            OLD_FORMAT
        } else {
            "failed to open PKCS#12 container"
        })
    })
}
