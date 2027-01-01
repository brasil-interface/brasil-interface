"""Detached CMS (PKCS#7) signing using an A1 PKCS#12 (.pfx/.p12) certificate."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Literal

from asn1crypto import core, parser
from asn1crypto import x509 as asn1_x509
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs7, pkcs12
from cryptography.x509.oid import PublicKeyAlgorithmOID

from brasil_interface_crypto._pfx_limits import is_within_limits
from brasil_interface_crypto.icp_certificate import (
    BrasilInterfaceCryptoError,
    CryptoErrorKind,
    check_crl_names,
)

MAX_PFX_BYTES = 262_144
MAX_PASSWORD_BYTES = 1_024

HashAlgorithm = Literal["SHA-256", "SHA-384", "SHA-512"]

_HASH_MAP: dict[str, hashes.HashAlgorithm] = {
    "SHA-256": hashes.SHA256(),
    "SHA-384": hashes.SHA384(),
    "SHA-512": hashes.SHA512(),
}


# RFC 4514 section 3. Any other attribute is written as its dotted OID.
_ATTRIBUTE_NAMES = {
    "2.5.4.3": "CN",
    "2.5.4.6": "C",
    "2.5.4.7": "L",
    "2.5.4.8": "ST",
    "2.5.4.9": "STREET",
    "2.5.4.10": "O",
    "2.5.4.11": "OU",
    "0.9.2342.19200300.100.1.1": "UID",
    "0.9.2342.19200300.100.1.25": "DC",
}
_TEXT_ENCODINGS = {12: "utf-8", 19: "ascii", 22: "ascii"}  # UTF8String, PrintableString, IA5String


def _escape_value(value: str) -> str:
    """Escape an attribute value per RFC 4514 section 2.4."""
    last = len(value) - 1
    out: list[str] = []
    for i, ch in enumerate(value):
        if ch == "\0":
            out.append("\\00")
        elif ch in '\\,+"<>;' or (i == 0 and ch in " #") or (i == last and ch == " "):
            out.append("\\" + ch)
        else:
            out.append(ch)
    return "".join(out)


class _Attribute(core.Sequence):  # type: ignore[misc]
    """An attribute with its value unread: asn1crypto's own type rejects some valid values."""

    _fields = [("type", core.ObjectIdentifier), ("value", core.Any)]


class _Attributes(core.SetOf):  # type: ignore[misc]
    _child_spec = _Attribute


class _Name(core.SequenceOf):  # type: ignore[misc]
    _child_spec = _Attributes


def _format_attribute(oid: str, der: bytes) -> str:
    name = _ATTRIBUTE_NAMES.get(oid)
    tag_class, method, tag, _, contents, _ = parser.parse(der, strict=True)
    if name is not None and (tag_class, method) == (0, 0) and tag in _TEXT_ENCODINGS:
        try:
            return f"{name}={_escape_value(contents.decode(_TEXT_ENCODINGS[tag]))}"
        except UnicodeDecodeError:
            pass
    return f"{name or oid}=#{der.hex()}"


def _format_subject(cert: x509.Certificate) -> str:
    """Format a subject as cmsSign.R5 says. `cert.subject` rejects some valid values."""
    tbs = asn1_x509.TbsCertificate.load(cert.tbs_certificate_bytes, strict=True)
    rdns = _Name.load(tbs["subject"].dump(), strict=True)
    return ",".join(
        "+".join(_format_attribute(attr["type"].dotted, attr["value"].dump()) for attr in rdn)
        for rdn in reversed(list(rdns))
    )


@dataclass(frozen=True)
class CmsSignInput:
    content: bytes
    pfx: bytes = field(repr=False)
    password: str = field(repr=False)
    hash_algorithm: HashAlgorithm | None = "SHA-256"


@dataclass(frozen=True)
class CmsSignResult:
    signature: bytes
    format: Literal["cms_detached_der"]
    hash_algorithm: HashAlgorithm
    signer_subject: str
    signer_serial_number: str


def _check_types(data: CmsSignInput) -> None:
    """Refuse what the types do not stop at run time, such as a text as the content."""
    if not isinstance(data, CmsSignInput):
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_ARGUMENT,
            function="cmsSign.sign",
            field="data",
            rule="C-OPT-2",
            message="data must be a CmsSignInput",
        )
    for name, kinds, error, rule in (
        ("content", (bytes, type(None)), CryptoErrorKind.INVALID_INPUT, "cmsSign.R1"),
        ("pfx", (bytes, type(None)), CryptoErrorKind.INVALID_INPUT, "cmsSign.R1"),
        ("password", (str,), CryptoErrorKind.INVALID_ARGUMENT, "cmsSign.R1"),
        ("hash_algorithm", (str, type(None)), CryptoErrorKind.INVALID_ARGUMENT, "cmsSign.R4"),
    ):
        if not isinstance(getattr(data, name), kinds):
            raise BrasilInterfaceCryptoError(
                kind=error,
                function="cmsSign.sign",
                field="hashAlgorithm" if name == "hash_algorithm" else name,
                rule=rule,
                message=f"{name} has the wrong type",
            )


def sign_cms(data: CmsSignInput) -> CmsSignResult:
    """Sign document bytes with an A1 PKCS#12 container, returning detached DER CMS SignedData.

    It signs with an expired certificate too, and does not check revocation (cmsSign.R6). Check the
    certificate first with `inspect_certificate`. It takes the certificate as PEM:
    `openssl pkcs12 -in a1.pfx -clcerts -nokeys -out cert.pem`

    Example:
        info = inspect_certificate(cert_pem, intermediates_pem=chain, purpose="signing")
        if not info.chain_valid:
            raise ValueError(info.failure_reason)  # such as "expired"
        signed = sign_cms(CmsSignInput(content=content, pfx=pfx, password=password))

    """
    _check_types(data)
    hash_algorithm: HashAlgorithm = (
        "SHA-256" if data.hash_algorithm is None else data.hash_algorithm
    )
    if not data.content:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="content",
            rule="cmsSign.R1",
            message="content must not be empty",
        )
    if not data.pfx:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="pfx",
            rule="cmsSign.R1",
            message="pfx must not be empty",
        )
    if len(data.pfx) > MAX_PFX_BYTES:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="pfx",
            rule="cmsSign.R1",
            message=f"pfx exceeds maximum size of {MAX_PFX_BYTES} bytes",
        )
    try:
        pw_bytes = data.password.encode("utf-8")
    except UnicodeEncodeError:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_ARGUMENT,
            function="cmsSign.sign",
            field="password",
            rule="cmsSign.R1",
            message="password is not valid UTF-8",
        ) from None
    if len(pw_bytes) > MAX_PASSWORD_BYTES:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_ARGUMENT,
            function="cmsSign.sign",
            field="password",
            rule="cmsSign.R1",
            message=f"password exceeds maximum size of {MAX_PASSWORD_BYTES} bytes",
        )
    # OpenSSL's binding panics on it, and the panic prints the password.
    if "\0" in data.password:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_ARGUMENT,
            function="cmsSign.sign",
            field="password",
            rule="cmsSign.R1",
            message="password must not have a NUL character",
        )
    hash_alg = _HASH_MAP.get(hash_algorithm)
    if hash_alg is None:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_ARGUMENT,
            function="cmsSign.sign",
            field="hashAlgorithm",
            rule="cmsSign.R4",
            message="unsupported hash algorithm; use SHA-256, SHA-384, or SHA-512",
        )

    try:
        within_limits = is_within_limits(data.pfx)
    except Exception:
        within_limits = False
    if not within_limits:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="pfx",
            rule="cmsSign.R2",
            message="PKCS#12 is malformed, has two private keys or asks for too many iterations",
        )

    try:
        private_key, cert, additional_certs = pkcs12.load_key_and_certificates(
            data.pfx, pw_bytes if pw_bytes else None
        )
        for certificate in filter(None, [cert, *additional_certs]):
            check_crl_names(certificate)
    except Exception:
        # Never include password, pfx bytes, or key material in the error message.
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="pfx",
            rule="cmsSign.R2",
            message="failed to open PKCS#12 container (malformed file or wrong password)",
        ) from None

    if private_key is None or cert is None:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="pfx",
            rule="cmsSign.R2",
            message="PKCS#12 container does not contain both a private key and certificate",
        )

    if (
        not isinstance(private_key, rsa.RSAPrivateKey)
        or private_key.key_size < 2048
        or cert.public_key_algorithm_oid != PublicKeyAlgorithmOID.RSAES_PKCS1_v1_5
    ):
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="pfx",
            rule="cmsSign.R3",
            message="signing key must be RSA >= 2048 bits",
        )

    try:
        signer_subject = _format_subject(cert)
    except Exception:
        raise BrasilInterfaceCryptoError(
            kind=CryptoErrorKind.INVALID_INPUT,
            function="cmsSign.sign",
            field="pfx",
            rule="cmsSign.R5",
            message="certificate subject is malformed",
        ) from None

    builder = (
        pkcs7.PKCS7SignatureBuilder().set_data(data.content).add_signer(cert, private_key, hash_alg)
    )
    if additional_certs:
        for extra in additional_certs:
            builder = builder.add_certificate(extra)

    sig_der = builder.sign(
        serialization.Encoding.DER,
        [pkcs7.PKCS7Options.DetachedSignature, pkcs7.PKCS7Options.Binary],
    )

    return CmsSignResult(
        signature=sig_der,
        format="cms_detached_der",
        hash_algorithm=hash_algorithm,
        signer_subject=signer_subject,
        signer_serial_number=format(cert.serial_number, "x"),
    )
