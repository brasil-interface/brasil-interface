"""The signature algorithms and keys a certificate chain may use (icpCertificate.R3).

It is a list of what passes, read from the certificate itself, because one algorithm has many names.
"""

from __future__ import annotations

from asn1crypto import keys as asn1_keys
from asn1crypto import x509 as asn1_x509

RSA = "1.2.840.113549.1.1.1"
RSA_PSS = "1.2.840.113549.1.1.10"
MGF1 = "1.2.840.113549.1.1.8"
EC = "1.2.840.10045.2.1"
# SHA-256, SHA-384 and SHA-512, with RSA PKCS #1 v1.5 and with ECDSA.
SIGNATURES = {
    "1.2.840.113549.1.1.11",
    "1.2.840.113549.1.1.12",
    "1.2.840.113549.1.1.13",
    "1.2.840.10045.4.3.2",
    "1.2.840.10045.4.3.3",
    "1.2.840.10045.4.3.4",
}
HASHES = {"2.16.840.1.101.3.4.2.1", "2.16.840.1.101.3.4.2.2", "2.16.840.1.101.3.4.2.3"}
CURVES = {"1.2.840.10045.3.1.7", "1.3.132.0.34", "1.3.132.0.35"}


def signature_allowed(cert: asn1_x509.Certificate) -> bool:
    algorithm = cert["signature_algorithm"]
    if algorithm.dump() != cert["tbs_certificate"]["signature"].dump():
        raise ValueError("two signature algorithms")
    name = algorithm["algorithm"].dotted
    if name != RSA_PSS:
        return name in SIGNATURES
    params = algorithm["parameters"]
    mask = params["mask_gen_algorithm"]
    return (
        params["hash_algorithm"]["algorithm"].dotted in HASHES
        and mask["algorithm"].dotted == MGF1
        and mask["parameters"]["algorithm"].dotted in HASHES
    )


def key_allowed(cert: asn1_x509.Certificate) -> bool:
    info = cert["tbs_certificate"]["subject_public_key_info"]
    name = info["algorithm"]["algorithm"].dotted
    if name == EC:
        curve = info["algorithm"]["parameters"]
        return curve.name == "named" and curve.chosen.dotted in CURVES
    if name not in (RSA, RSA_PSS):
        return False
    key = asn1_keys.RSAPublicKey.load(bytes(info["public_key"]), strict=True)
    exponent = key["public_exponent"].native
    return (
        2048 <= key["modulus"].native.bit_length() <= 8192
        and 3 <= exponent <= 4_294_967_295
        and exponent % 2 == 1
    )
