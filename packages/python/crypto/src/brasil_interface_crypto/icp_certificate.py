"""Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates."""

from __future__ import annotations

import asyncio
import re
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, replace
from datetime import UTC, date, datetime
from enum import StrEnum

from asn1crypto import core as asn1_core
from asn1crypto import x509 as asn1_x509
from cryptography import x509
from cryptography.hazmat.primitives.serialization import Encoding
from cryptography.x509.oid import ExtendedKeyUsageOID, ExtensionOID, ObjectIdentifier
from pyhanko_certvalidator import CertificateValidator, ValidationContext
from pyhanko_certvalidator.authority import TrustAnchor
from pyhanko_certvalidator.errors import (
    DisallowedAlgorithmError,
    ExpiredError,
    NotYetValidError,
    PathBuildingError,
)
from pyhanko_certvalidator.registry import CertificateRegistry, TrustManager

from brasil_interface_crypto.algorithms import key_allowed, signature_allowed
from brasil_interface_crypto.roots import DEFAULT_ROOTS_PEM

OID_ICP_CPF = ObjectIdentifier("2.16.76.1.3.1")
OID_ICP_CNPJ = ObjectIdentifier("2.16.76.1.3.3")
OID_ICP_CPF_RESP = ObjectIdentifier("2.16.76.1.3.4")
VALID_PURPOSES = {"any", "signing", "clientAuth"}

# icpCertificate.R3: the most CA certificates allowed between the certificate and the root.
MAX_CHAIN_CAS = 3
# pyhanko-certvalidator follows names without a limit, so its search stops after this many lookups.
MAX_ISSUER_LOOKUPS = 30
# icpCertificate.R1: the longest PEM text that is read.
MAX_PEM_CHARS = 65_536
PEM_BEGIN = "-----BEGIN CERTIFICATE-----"
PEM_END = "-----END CERTIFICATE-----"
# icpCertificate.R1: the most intermediates, and the most characters they can have together.
MAX_INTERMEDIATES = 128
MAX_INTERMEDIATES_CHARS = 524_288

# icpCertificate.R2: the types a value can have. Only spaces are dropped around it, and the eight
# characters before the CPF are printable ASCII, so another one in front never shifts the digits.
VALUE_TYPES = (
    asn1_core.OctetString,
    asn1_core.PrintableString,
    asn1_core.UTF8String,
    asn1_core.IA5String,
)
CPF_VALUE = re.compile(rb" *[\x21-\x7e][\x20-\x7e]{7}([0-9]{11})")
CNPJ_VALUE = re.compile(rb" *([0-9A-Za-z]{12}[0-9]{2}) *")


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
    purpose: str | None = "any",
) -> IcpCertificateInfo:
    """Inspect a PEM X.509 certificate and verify its ICP-Brasil chain offline."""
    purpose = "any" if purpose is None else purpose
    if not isinstance(purpose, str) or purpose not in VALID_PURPOSES:
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_ARGUMENT,
            "icpCertificate.inspect",
            "unsupported purpose",
            "icpCertificate.R5",
            field="purpose",
        )

    check_time = _parse_now(now)
    _check_texts("intermediatesPem", intermediates_pem)
    _check_texts("rootsPem", roots_pem)
    pems = intermediates_pem or []
    if len(pems) > MAX_INTERMEDIATES or sum(map(len, pems)) > MAX_INTERMEDIATES_CHARS:
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_ARGUMENT,
            "icpCertificate.inspect",
            "intermediates_pem too long",
            "icpCertificate.R1",
            field="intermediatesPem",
        )
    cert, info, allowed = _parse_cert(cert_pem)
    reason = _precheck(cert, info, allowed, check_time, purpose)
    reason = reason or _verify_chain(cert, pems, roots_pem, check_time)
    return replace(
        info,
        chain_valid=reason is None,
        status="invalid" if reason else "chain_ok_revocation_unchecked",
        failure_reason=reason,
    )


def _check_texts(field: str, value: object) -> None:
    """Refuse a single text, or anything else that is not a list of texts (C-OPT-2)."""
    if value is None or (
        isinstance(value, (list, tuple)) and all(isinstance(text, str) for text in value)
    ):
        return
    raise BrasilInterfaceCryptoError(
        CryptoErrorKind.INVALID_ARGUMENT,
        "icpCertificate.inspect",
        f"{field} must be a list of PEM texts",
        "C-OPT-2",
        field=field,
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


def _read_pem(pem: str) -> x509.Certificate:
    if len(pem) > MAX_PEM_CHARS:
        raise ValueError("PEM text too long")
    block = pem[pem.index("-----BEGIN ") :]
    if not block.startswith(PEM_BEGIN):
        raise ValueError("the first PEM block is not a certificate")
    block = block[: block.index(PEM_END) + len(PEM_END)]
    if block.rindex("-----BEGIN ") != 0:
        raise ValueError("a PEM block inside another one")
    cert = x509.load_pem_x509_certificate(block.encode("ascii"))
    _ = cert.extensions  # raises on one that is there twice
    check_crl_names(cert)
    return cert


def check_crl_names(cert: x509.Certificate) -> None:
    """Raise for a CRL address that is relative to the name of the issuer (icpCertificate.R1).

    Older versions of OpenSSL take seconds and hundreds of megabytes to read many of them
    (CVE-2026-35189). ICP-Brasil uses only full addresses.
    """
    for extension in _to_asn1(cert)["tbs_certificate"]["extensions"]:
        if extension["extn_id"].native != "crl_distribution_points":
            continue
        for point in extension["extn_value"].parsed:
            name = point["distribution_point"]
            if isinstance(name, asn1_core.Choice) and name.name == "name_relative_to_crl_issuer":
                raise ValueError("a relative CRL name")


def _to_asn1(cert: x509.Certificate) -> asn1_x509.Certificate:
    return asn1_x509.Certificate.load(cert.public_bytes(Encoding.DER), strict=True)


def _parse_cert(cert_pem: str) -> tuple[x509.Certificate, IcpCertificateInfo, bool]:
    try:
        cert = _read_pem(cert_pem)
        asn1 = _to_asn1(cert)
        return cert, _read_info(cert), signature_allowed(asn1) and key_allowed(asn1)
    except Exception as exc:  # the libraries raise many types, some when a field is read
        raise BrasilInterfaceCryptoError(
            CryptoErrorKind.INVALID_INPUT,
            "icpCertificate.inspect",
            "invalid PEM certificate",
            "icpCertificate.R1",
        ) from exc


def _read_info(cert: x509.Certificate) -> IcpCertificateInfo:
    """Read every field that is returned. The result of the chain is filled in later."""
    kind, cpf, cnpj = _extract_icp_holder(cert)
    return IcpCertificateInfo(
        kind=kind,
        cpf=cpf,
        cnpj=cnpj,
        subject=cert.subject.rfc4514_string(),
        issuer=cert.issuer.rfc4514_string(),
        serial_number=format(cert.serial_number, "x"),
        valid_from=cert.not_valid_before_utc.strftime("%Y-%m-%d"),
        valid_until=cert.not_valid_after_utc.strftime("%Y-%m-%d"),
        purposes=_extract_purposes(cert),
        chain_valid=False,
        revocation="not_checked",
        status="invalid",
        failure_reason=None,
    )


def _read_intermediates(pems: list[str]) -> list[asn1_x509.Certificate]:
    """Leave out what cannot be read or has an algorithm outside the list of icpCertificate.R3."""
    found = []
    for pem in pems:
        try:
            cert = _read_pem(pem)
            asn1 = _to_asn1(cert)
            if signature_allowed(asn1) and key_allowed(asn1):
                _ = cert.public_key(), cert.extensions, cert.subject, cert.issuer
                _ = cert.not_valid_before_utc, cert.not_valid_after_utc, cert.version
                found.append(asn1)
        except Exception:
            continue
    return found


def _precheck(
    cert: x509.Certificate,
    info: IcpCertificateInfo,
    allowed: bool,
    check_time: datetime,
    purpose: str,
) -> str | None:
    if not allowed:
        return "weak_algorithm"
    if not _matches_purpose(cert, info.purposes, purpose):
        return "wrong_purpose"
    if check_time < cert.not_valid_before_utc:
        return "not_yet_valid"
    if check_time > cert.not_valid_after_utc:
        return "expired"
    return None


def _verify_chain(
    cert: x509.Certificate,
    intermediates_pem: list[str],
    roots_pem: list[str] | None,
    check_time: datetime,
) -> str | None:
    """Return the reason of the failure, or None."""
    try:
        root_ders = [
            _read_pem(r).public_bytes(Encoding.DER) for r in roots_pem or DEFAULT_ROOTS_PEM
        ]
        inters = _read_intermediates(intermediates_pem)
        leaf_der = cert.public_bytes(Encoding.DER)
        ctx = ValidationContext(
            trust_roots=[asn1_x509.Certificate.load(der) for der in root_ders],
            moment=check_time,
            allow_fetching=False,
            revocation_mode="soft-fail",
            certificate_registry=_LimitedRegistry(),
        )
        validator = CertificateValidator(
            asn1_x509.Certificate.load(leaf_der),
            intermediate_certs=inters,
            validation_context=ctx,
        )
        # A thread of its own, because asyncio.run fails where an event loop already runs.
        with ThreadPoolExecutor(max_workers=1) as pool:
            usage = validator.async_validate_usage(key_usage=set())
            path = list(pool.submit(asyncio.run, usage).result())
        if len(path) > MAX_CHAIN_CAS + 2:  # the certificate, the CAs and the root
            return "unknown_root"
        # pyhanko-certvalidator knows a root by its name and key, so both ends are compared here.
        if path[-1].dump() != leaf_der or path[0].dump() not in root_ders:
            return "unknown_root"
        # The others were checked before the search. The signature of the root is not checked.
        if not key_allowed(path[0]):
            return "weak_algorithm"
        root = x509.load_der_x509_certificate(path[0].dump())
        if check_time > root.not_valid_after_utc:
            return "expired"
        if check_time < root.not_valid_before_utc:
            return "not_yet_valid"
    except PathBuildingError:
        return "unknown_root"
    except DisallowedAlgorithmError:
        return "weak_algorithm"
    except ExpiredError:
        return "expired"
    except NotYetValidError:
        return "not_yet_valid"
    except Exception:
        return "invalid_chain"
    return None


def _matches_purpose(cert: x509.Certificate, purposes: list[str], purpose: str) -> bool:
    if purpose == "signing":
        return (
            "digitalSignature" in purposes or "contentCommitment" in purposes
        ) and not _is_ca_or_website(cert)
    if purpose == "clientAuth":
        return "digitalSignature" in purposes and "clientAuth" in purposes
    return True


def _is_ca_or_website(cert: x509.Certificate) -> bool:
    """Tell the certificates that icpCertificate.R5 keeps out of signing."""
    return any(
        (isinstance(ext.value, x509.BasicConstraints) and ext.value.ca)
        or (
            isinstance(ext.value, x509.ExtendedKeyUsage)
            and ExtendedKeyUsageOID.SERVER_AUTH in ext.value
        )
        for ext in cert.extensions
    )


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
            raw = _string_value(other.value)
            if other.type_id in (OID_ICP_CPF, OID_ICP_CPF_RESP):
                if found := CPF_VALUE.match(raw):
                    if other.type_id == OID_ICP_CPF:
                        cpf = found[1].decode("ascii")
                    else:
                        cpf_resp = found[1].decode("ascii")
            elif other.type_id == OID_ICP_CNPJ and (found := CNPJ_VALUE.fullmatch(raw)):
                cnpj = found[1].decode("ascii").upper()
    except x509.ExtensionNotFound:
        pass
    cpf = cpf or cpf_resp
    if cnpj is not None:
        return "eCNPJ", cpf, cnpj
    if cpf is not None:
        return "eCPF", cpf, None
    return "other", None, None


def _string_value(der: bytes) -> bytes:
    """Return the content of the DER value, or b"" for a type R2 does not allow."""
    try:
        value = asn1_core.load(der, strict=True)
    except ValueError:
        return b""
    is_primitive = value.method == 0
    return value.contents if is_primitive and isinstance(value, VALUE_TYPES) else b""
