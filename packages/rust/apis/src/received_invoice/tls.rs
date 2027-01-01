//! The certificate and the key of the company, from PEM text to the TLS of `ureq` (`receivedInvoice.R2`). Nothing here
//! goes to a file, and no error of a library goes on: it may quote the text (`receivedInvoice.R10`).

use std::sync::Arc;

use ::aws_lc_rs::rsa::KeyPair;
use rustls::crypto::{CryptoProvider, aws_lc_rs};
use rustls::pki_types::pem::PemObject as _;
use rustls::pki_types::{CertificateDer, PrivateKeyDer};
use rustls::server::ParsedCertificate;
use rustls::sign::{CertifiedKey, SigningKey};
use ureq::tls::{Certificate, ClientCert, PemItem, PrivateKey, RootCerts, TlsConfig, parse_pem};

const BEGIN: &str = "-----BEGIN ";
const END: &str = "-----END ";

/// A key that can be read. `signer` is none for an RSA key too small for the TLS.
pub struct Key {
    key: PrivateKey<'static>,
    signer: Option<Arc<dyn SigningKey>>,
}

/// Why a certificate and a key that can be read do not go together.
#[derive(Debug, PartialEq, Eq)]
pub enum Mismatch {
    OtherKey,
    WeakKey,
}

/// The text without the U+FEFF that some editors write at its start.
fn without_mark(text: &str) -> &str {
    text.strip_prefix('\u{feff}').unwrap_or(text)
}

/// The certificates and keys of a PEM text, or none when a block cannot be read or does not end. The reader skips a
/// marker that does not start its line, and a block that another one interrupts: a chain would go without it.
fn blocks_of(text: &str) -> Option<Vec<PemItem<'static>>> {
    let text = without_mark(text);
    let begun = text.matches(BEGIN).count();
    let lines = text.split(['\r', '\n']);
    let seen = lines.filter(|line| line.starts_with(BEGIN)).count();
    if begun != seen || begun != text.matches(END).count() {
        return None;
    }
    parse_pem(text.as_bytes()).collect::<Result<_, _>>().ok()
}

/// All the certificates of a PEM text, at least one. Each is parsed here: `ureq` skips a root that it cannot read, and
/// `rustls` does not look at the ones after the first.
pub fn certificates_of(text: &str) -> Option<Vec<Certificate<'static>>> {
    let blocks = blocks_of(text)?.into_iter();
    let found: Vec<_> = blocks
        .filter_map(|block| match block {
            PemItem::Certificate(certificate) => Some(certificate),
            _ => None,
        })
        .collect();
    let is_good = |found: &Certificate<'_>| {
        let der = CertificateDer::from(found.der());
        ParsedCertificate::try_from(&der).is_ok()
    };
    (!found.is_empty() && found.iter().all(is_good)).then_some(found)
}

/// The first key of a PEM text, or none when there is none that the TLS can read, as an encrypted one.
pub fn key_of(text: &str) -> Option<Key> {
    let key = blocks_of(text)?.into_iter().find_map(|block| match block {
        PemItem::PrivateKey(key) => Some(key),
        _ => None,
    })?;
    // The same block and reader as `ureq`, in the type of `rustls`.
    let der = PrivateKeyDer::from_pem_slice(without_mark(text).as_bytes()).ok();
    let is_weak = der.as_ref().is_some_and(is_too_small);
    // The provider that `ureq` takes.
    let provider = CryptoProvider::get_default()
        .cloned()
        .unwrap_or_else(|| Arc::new(aws_lc_rs::default_provider()));
    let signer = der.and_then(|der| provider.key_provider.load_private_key(der).ok());
    (signer.is_some() || is_weak).then_some(Key { key, signer })
}

/// Whether it is an RSA key of fewer than 2048 bits, which `rustls` refuses as any other text.
fn is_too_small(key: &PrivateKeyDer<'_>) -> bool {
    let read = match key {
        PrivateKeyDer::Pkcs1(key) => KeyPair::from_der(key.secret_pkcs1_der()),
        _ => KeyPair::from_pkcs8(key.secret_der()),
    };
    read.is_err_and(|error| error.to_string() == "TooSmall")
}

/// The TLS that shows the certificate of the company, and trusts only `roots`, or the public ones of `ureq`. `ureq`
/// panics on a pair that does not match, so that is checked here.
pub fn tls_of(
    certificates: &[Certificate<'static>],
    key: Key,
    roots: Option<&[Certificate<'static>]>,
) -> Result<TlsConfig, Mismatch> {
    let signer = key.signer.ok_or(Mismatch::WeakKey)?;
    let chain = certificates.iter().map(|c| c.der().to_vec().into());
    CertifiedKey::new(chain.collect(), signer)
        .keys_match()
        .map_err(|_| Mismatch::OtherKey)?;
    let roots = roots.map_or(RootCerts::WebPki, RootCerts::new_with_certs);
    Ok(TlsConfig::builder()
        .client_cert(Some(ClientCert::new_with_certs(certificates, key.key)))
        .root_certs(roots)
        .build())
}
