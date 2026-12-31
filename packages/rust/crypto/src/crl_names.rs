//! The CRL addresses of a certificate, checked before OpenSSL reads a PEM certificate and after it opened a `.pfx`.

use x509_cert::Certificate as ParsedCert;
use x509_cert::der::Decode;
use x509_cert::der::asn1::ObjectIdentifier;
use x509_cert::ext::pkix::CrlDistributionPoints;
use x509_cert::ext::pkix::crl::dp::DistributionPoint;
use x509_cert::ext::pkix::name::DistributionPointName;

const OID_CRL_POINTS: ObjectIdentifier = ObjectIdentifier::new_unwrap("2.5.29.31");

/// Whether the certificate has a CRL address that is relative to the name of its issuer, or one that cannot be read
/// (icpCertificate.R1). Older versions of OpenSSL copy that name once for each, so 38 kB take seconds and hundreds of
/// megabytes (CVE-2026-35189). ICP-Brasil uses only full addresses.
pub(crate) fn has_relative_crl_name(cert: &ParsedCert) -> bool {
    let mut extensions = cert.tbs_certificate.extensions.iter().flatten();
    let relative = |point: &DistributionPoint| {
        let name = &point.distribution_point;
        matches!(
            name,
            Some(DistributionPointName::NameRelativeToCRLIssuer(_))
        )
    };
    extensions.any(|ext| {
        ext.extn_id == OID_CRL_POINTS
            && CrlDistributionPoints::from_der(ext.extn_value.as_bytes())
                .map_or(true, |points| points.0.iter().any(relative))
    })
}
