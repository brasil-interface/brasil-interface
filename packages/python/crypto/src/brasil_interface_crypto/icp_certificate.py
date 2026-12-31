"""Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates."""

from __future__ import annotations

import asyncio
import re
from collections.abc import Iterator
from dataclasses import dataclass
from datetime import UTC, date, datetime
from enum import StrEnum

from asn1crypto import x509 as asn1_x509
from cryptography import x509
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import ExtendedKeyUsageOID, ExtensionOID, ObjectIdentifier
from pyhanko_certvalidator import CertificateValidator, ValidationContext
from pyhanko_certvalidator.authority import TrustAnchor
from pyhanko_certvalidator.errors import PathBuildingError, PathValidationError
from pyhanko_certvalidator.registry import CertificateRegistry, TrustManager

from brasil_interface_crypto.roots import DEFAULT_ROOTS_PEM

OID_ICP_CPF = ObjectIdentifier("2.16.76.1.3.1")
OID_ICP_CNPJ = ObjectIdentifier("2.16.76.1.3.3")
OID_ICP_CPF_RESP = ObjectIdentifier("2.16.76.1.3.4")
WEAK_HASHES = {"md2", "md5", "sha1"}
VALID_PURPOSES = {"any", "signing", "clientAuth"}

# icpCertificate.R3: the most CA certificates allowed between the certificate and the root.
MAX_CHAIN_CAS = 3
# pyhanko-certvalidator follows names without a limit, so its search stops after this many lookups.
MAX_ISSUER_LOOKUPS = 100


class CryptoErrorKind(StrEnum):
    INVALID_INPUT = "invalid_input"
    INVALID_ARGUMENT = "invalid_argument"


class BrasilInterfaceCryptoError(ValueError):
    """Structured error for brasil_interface_crypto."""

    def __init__(
        self,
        kind: CryptoErrorKind,
        function: str,
        message: str,
        rule: str,
        field: str | None = None,
    ) -> None:
        super().__init__(message)
        self.kind = kind
        self.function = function
        self.rule = rule
        self.field = field


@dataclass(frozen=True)
class IcpCertificateInfo:
    kind: str
    cpf: str | None
    cnpj: str | None
    subject: str
    issuer: str
    serial_number: str
    valid_from: str
    valid_until: str
    purposes: list[str]
    chain_valid: bool
    revocation: str
    status: str
    failure_reason: str | None


class _LimitedRegistry(CertificateRegistry):
    """Certificate registry that ends the search for a path after too many issuer lookups."""

    def __init__(self) -> None:
        super().__init__()
        self._lookups = 0

    def find_potential_issuers(
        self, cert: asn1_x509.Certificate, trust_manager: TrustManager
    ) -> Iterator[TrustAnchor | asn1_x509.Certificate]:
        self._lookups += 1
        if self._lookups > MAX_ISSUER_LOOKUPS:
            raise PathBuildingError("too many issuer lookups")
        return super().find_potential_issuers(cert, trust_manager)


def inspect_certificate(
    cert_pem: str,
    *,
    intermediates_pem: list[str] | None = None,
    roots_pem: list[str] | None = None,
    now: str | None = None,
    purpose: str = "any",
) -> IcpCertificateInfo:
    """Inspect a PEM X.509 certificate and verify its ICP-Brasil chain offline."""
    if purpose not in VALID_PURPOSES:
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_ARGUMENT,
            "icpCertificate.inspect",
            "unsupported purpose",
            "icpCertificate.R5",
            field="purpose",
        )

    check_time = _parse_now(now)
    cert = _parse_cert(cert_pem)
    kind, cpf, cnpj = _extract_icp_holder(cert)
    purposes = _extract_purposes(cert)
    chain_valid, failure_reason = _verify_chain(
        cert,
        intermediates_pem or [],
        roots_pem,
        check_time,
        purpose,
    )

    return IcpCertificateInfo(
        kind=kind,
        cpf=cpf,
        cnpj=cnpj,
        subject=cert.subject.rfc4514_string(),
        issuer=cert.issuer.rfc4514_string(),
        serial_number=format(cert.serial_number, "x"),
        valid_from=cert.not_valid_before_utc.strftime("%Y-%m-%d"),
        valid_until=cert.not_valid_after_utc.strftime("%Y-%m-%d"),
        purposes=purposes,
        chain_valid=chain_valid,
        revocation="not_checked",
        status="chain_ok_revocation_unchecked" if chain_valid else "invalid",
        failure_reason=failure_reason,
    )


def _parse_now(now: str | None) -> datetime:
    if now is None:
        return datetime.now(UTC)
    if not isinstance(now, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", now):
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_ARGUMENT,
            "icpCertificate.inspect",
            "now must be YYYY-MM-DD",
            "C-SIG-10",
            field="now",
        )
    try:
        d = date.fromisoformat(now)
    except (TypeError, ValueError) as exc:
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_ARGUMENT,
            "icpCertificate.inspect",
            "now must be YYYY-MM-DD",
            "C-SIG-10",
            field="now",
        ) from exc
    return datetime(d.year, d.month, d.day, tzinfo=UTC)


def _parse_cert(cert_pem: str) -> x509.Certificate:
    if not isinstance(cert_pem, str) or "BEGIN CERTIFICATE" not in cert_pem:
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_INPUT,
            "icpCertificate.inspect",
            "invalid PEM certificate",
            "icpCertificate.R1",
        )
    try:
        return x509.load_pem_x509_certificate(cert_pem.encode("utf-8"))
    except ValueError as exc:
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_INPUT,
            "icpCertificate.inspect",
            "invalid PEM certificate",
            "icpCertificate.R1",
        ) from exc


def _verify_chain(
    cert: x509.Certificate,
    intermediates_pem: list[str],
    roots_pem: list[str] | None,
    check_time: datetime,
    purpose: str,
) -> tuple[bool, str | None]:
    if cert.signature_hash_algorithm and cert.signature_hash_algorithm.name.lower() in WEAK_HASHES:
        return False, "weak_algorithm"
    pub = cert.public_key()
    if isinstance(pub, rsa.RSAPublicKey) and pub.key_size < 2048:
        return False, "weak_algorithm"
    if not _matches_purpose(cert, purpose):
        return False, "wrong_purpose"
    if check_time < cert.not_valid_before_utc:
        return False, "not_yet_valid"
    if check_time > cert.not_valid_after_utc:
        return False, "expired"

    try:
        roots = [
            asn1_x509.Certificate.load(
                x509.load_pem_x509_certificate(r.encode("utf-8")).public_bytes(
                    encoding=__import__(
                        "cryptography.hazmat.primitives.serialization", fromlist=["Encoding"]
                    ).Encoding.DER
                )
            )
            for r in (roots_pem if roots_pem else DEFAULT_ROOTS_PEM)
        ]
        inters = []
        for im in intermediates_pem:
            try:
                inters.append(
                    asn1_x509.Certificate.load(
                        x509.load_pem_x509_certificate(im.encode("utf-8")).public_bytes(
                            encoding=__import__(
                                "cryptography.hazmat.primitives.serialization",
                                fromlist=["Encoding"],
                            ).Encoding.DER
                        )
                    )
                )
            except Exception:
                continue
        from cryptography.hazmat.primitives.serialization import Encoding

        leaf_asn1 = asn1_x509.Certificate.load(cert.public_bytes(Encoding.DER))
        ctx = ValidationContext(
            trust_roots=roots,
            moment=check_time,
            allow_fetching=False,
            revocation_mode="soft-fail",
            certificate_registry=_LimitedRegistry(),
        )
        validator = CertificateValidator(
            leaf_asn1, intermediate_certs=inters, validation_context=ctx
        )
        path = asyncio.run(validator.async_validate_usage(key_usage=set()))
        if len(list(path)) > MAX_CHAIN_CAS + 2:  # the certificate, the CAs and the root
            return False, "unknown_root"
        for idx, c_asn1 in enumerate(path):
            c_crypto = x509.load_der_x509_certificate(c_asn1.dump())
            is_root = idx == 0
            if (
                not is_root
                and c_crypto.signature_hash_algorithm
                and c_crypto.signature_hash_algorithm.name.lower() in WEAK_HASHES
            ):
                return False, "weak_algorithm"
            c_pub = c_crypto.public_key()
            if isinstance(c_pub, rsa.RSAPublicKey) and c_pub.key_size < 2048:
                return False, "weak_algorithm"
            if check_time > c_crypto.not_valid_after_utc:
                return False, "expired"
            if check_time < c_crypto.not_valid_before_utc:
                return False, "not_yet_valid"
    except PathBuildingError:
        return False, "unknown_root"
    except PathValidationError as exc:
        msg = str(exc).lower()
        if "weak" in msg or "sha1" in msg or "sha-1" in msg or "md5" in msg or "algorithm" in msg:
            return False, "weak_algorithm"
        if "expired" in msg:
            return False, "expired"
        if "not valid until" in msg:
            return False, "not_yet_valid"
        return False, "invalid_chain"
    except Exception:
        return False, "invalid_chain"
    return True, None


def _matches_purpose(cert: x509.Certificate, purpose: str) -> bool:
    if purpose == "any":
        return True
    try:
        ku = cert.extensions.get_extension_for_oid(ExtensionOID.KEY_USAGE).value
    except x509.ExtensionNotFound:
        return False
    if purpose == "signing":
        return bool(ku.digital_signature or ku.content_commitment)
    if purpose == "clientAuth":
        if not ku.digital_signature:
            return False
        try:
            eku = cert.extensions.get_extension_for_oid(ExtensionOID.EXTENDED_KEY_USAGE).value
        except x509.ExtensionNotFound:
            return False
        return ExtendedKeyUsageOID.CLIENT_AUTH in eku
    return False


def _extract_purposes(cert: x509.Certificate) -> list[str]:
    out: list[str] = []
    try:
        ku = cert.extensions.get_extension_for_oid(ExtensionOID.KEY_USAGE).value
        if ku.digital_signature:
            out.append("digitalSignature")
        if ku.content_commitment:
            out.append("contentCommitment")
    except x509.ExtensionNotFound:
        pass
    try:
        eku = cert.extensions.get_extension_for_oid(ExtensionOID.EXTENDED_KEY_USAGE).value
        if ExtendedKeyUsageOID.CLIENT_AUTH in eku:
            out.append("clientAuth")
    except x509.ExtensionNotFound:
        pass
    return out


def _extract_icp_holder(cert: x509.Certificate) -> tuple[str, str | None, str | None]:
    cpf: str | None = None
    cpf_resp: str | None = None
    cnpj: str | None = None
    try:
        san = cert.extensions.get_extension_for_oid(ExtensionOID.SUBJECT_ALTERNATIVE_NAME).value
        for other in san.get_values_for_type(x509.OtherName):
            raw = _decode_asn1_str(other.value)
            if other.type_id in (OID_ICP_CPF, OID_ICP_CPF_RESP) and len(raw) >= 19:
                cand = raw[8:19]
                if len(cand) == 11 and cand.isdigit():
                    if other.type_id == OID_ICP_CPF:
                        cpf = cand
                    else:
                        cpf_resp = cand
            elif other.type_id == OID_ICP_CNPJ:
                up = raw.upper()
                if (
                    len(up) == 14
                    and all(ch.isdigit() or ("A" <= ch <= "Z") for ch in up[:12])
                    and up[12:].isdigit()
                ):
                    cnpj = up
    except x509.ExtensionNotFound:
        pass
    cpf = cpf or cpf_resp
    if cnpj is not None:
        return "eCNPJ", cpf, cnpj
    if cpf is not None:
        return "eCPF", cpf, None
    return "other", None, None


def _decode_asn1_str(raw: bytes) -> str:
    if len(raw) >= 2 and raw[0] in (0x04, 0x0C, 0x13, 0x16) and raw[1] == len(raw) - 2:
        return raw[2:].decode("utf-8", errors="ignore").strip()
    return raw.decode("utf-8", errors="ignore").strip()
