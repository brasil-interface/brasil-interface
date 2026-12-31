//! The signature algorithms and keys a certificate chain may use (icpCertificate.R3). It is a list of what passes, read
//! from the certificate itself, because OpenSSL has many names for one algorithm.

use x509_cert::der::asn1::{AnyRef, ContextSpecific, ObjectIdentifier, UintRef};
use x509_cert::der::{Decode, Error, ErrorKind, Reader, Result, TagNumber};
use x509_cert::spki::{AlgorithmIdentifierRef, SubjectPublicKeyInfoRef};

const fn oid(text: &str) -> ObjectIdentifier {
    ObjectIdentifier::new_unwrap(text)
}

const RSA: ObjectIdentifier = oid("1.2.840.113549.1.1.1");
const RSA_PSS: ObjectIdentifier = oid("1.2.840.113549.1.1.10");
const MGF1: ObjectIdentifier = oid("1.2.840.113549.1.1.8");
const EC: ObjectIdentifier = oid("1.2.840.10045.2.1");
/// SHA-256, SHA-384 and SHA-512, with RSA PKCS #1 v1.5 and with ECDSA.
const SIGNATURES: [ObjectIdentifier; 6] = [
    oid("1.2.840.113549.1.1.11"),
    oid("1.2.840.113549.1.1.12"),
    oid("1.2.840.113549.1.1.13"),
    oid("1.2.840.10045.4.3.2"),
    oid("1.2.840.10045.4.3.3"),
    oid("1.2.840.10045.4.3.4"),
];
const HASHES: [ObjectIdentifier; 3] = [
    oid("2.16.840.1.101.3.4.2.1"),
    oid("2.16.840.1.101.3.4.2.2"),
    oid("2.16.840.1.101.3.4.2.3"),
];
const CURVES: [ObjectIdentifier; 3] = [
    oid("1.2.840.10045.3.1.7"),
    oid("1.3.132.0.34"),
    oid("1.3.132.0.35"),
];

pub(crate) struct Allowed {
    pub signature: bool,
    pub key: bool,
}

/// Reads only the algorithms and the key, so a certificate with another field `x509-cert` does not know still passes.
pub(crate) fn read(der: &[u8]) -> Result<Allowed> {
    let certificate = AnyRef::from_der(der)?;
    certificate.sequence(|r| {
        let (inner, key) = AnyRef::decode(r)?.sequence(|tbs| {
            if tbs.peek_tag()?.is_context_specific() {
                AnyRef::decode(tbs)?; // the version
            }
            AnyRef::decode(tbs)?; // the serial number
            let inner = AlgorithmIdentifierRef::decode(tbs)?;
            for _issuer_validity_subject in 0..3 {
                AnyRef::decode(tbs)?;
            }
            let key = SubjectPublicKeyInfoRef::decode(tbs)?;
            tbs.read_slice(tbs.remaining_len())?;
            Ok((inner, key))
        })?;
        let outer = AlgorithmIdentifierRef::decode(r)?;
        AnyRef::decode(r)?; // the signature
        if inner != outer {
            return Err(Error::from(ErrorKind::Failed));
        }
        Ok(Allowed {
            signature: signature_allowed(&outer)?,
            key: key_allowed(&key)?,
        })
    })
}

fn params<'a>(algorithm: &AlgorithmIdentifierRef<'a>) -> Result<AnyRef<'a>> {
    algorithm.parameters.ok_or(ErrorKind::Failed.into())
}

fn signature_allowed(algorithm: &AlgorithmIdentifierRef<'_>) -> Result<bool> {
    if algorithm.oid != RSA_PSS {
        return Ok(SIGNATURES.contains(&algorithm.oid));
    }
    params(algorithm)?.sequence(|r| {
        let hash =
            ContextSpecific::<AlgorithmIdentifierRef<'_>>::decode_explicit(r, TagNumber::N0)?;
        let mask =
            ContextSpecific::<AlgorithmIdentifierRef<'_>>::decode_explicit(r, TagNumber::N1)?;
        r.read_slice(r.remaining_len())?;
        // A field that is not there has SHA-1 as its default.
        let (Some(hash), Some(mask)) = (hash, mask) else {
            return Ok(false);
        };
        let mask_hash = params(&mask.value)?.decode_as::<AlgorithmIdentifierRef<'_>>()?;
        Ok(mask.value.oid == MGF1
            && HASHES.contains(&hash.value.oid)
            && HASHES.contains(&mask_hash.oid))
    })
}

fn key_allowed(key: &SubjectPublicKeyInfoRef<'_>) -> Result<bool> {
    if key.algorithm.oid == EC {
        let curve = params(&key.algorithm)?.decode_as::<ObjectIdentifier>();
        return Ok(curve.is_ok_and(|curve| CURVES.contains(&curve)));
    }
    if key.algorithm.oid != RSA && key.algorithm.oid != RSA_PSS {
        return Ok(false);
    }
    AnyRef::from_der(key.subject_public_key.raw_bytes())?.sequence(|r| {
        let modulus = UintRef::decode(r)?.as_bytes();
        let exponent = UintRef::decode(r)?.as_bytes();
        let top = modulus
            .first()
            .map_or(0, |byte| byte.leading_zeros() as usize);
        let odd = exponent.last().is_some_and(|byte| byte % 2 == 1);
        Ok((2048..=8192).contains(&(modulus.len() * 8 - top))
            && odd
            && exponent.len() <= 4
            && exponent != [1])
    })
}
