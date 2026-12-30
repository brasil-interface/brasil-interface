# Copyright 2023-2026 Pietro Bondioli
"""Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to nfeCheck.R4)."""

from brasil_interface import cfop, cnpj, cpf, csosn, cst, ncm, nfe_key
from brasil_interface._normalise import trim
from brasil_interface.errors import BrasilInterfaceError, ErrorKind

__all__ = [
    "check",
    "check_item",
    "expected_total",
]


def _is_non_negative_int(value: int) -> bool:
    """Return whether `value` is a non-negative integer (excluding bool)."""
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def expected_total(
    products_total_cents: int,
    discount_cents: int,
    icms_deson_cents: int,
    additions_cents: int,
) -> int:
    """Compute the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, R2)."""
    if (
        not _is_non_negative_int(products_total_cents)
        or not _is_non_negative_int(discount_cents)
        or not _is_non_negative_int(icms_deson_cents)
        or not _is_non_negative_int(additions_cents)
    ):
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            "nfeCheck.expectedTotal",
            "all monetary amounts must be non-negative integers in cents",
            rule="nfeCheck.R1",
        )
    return products_total_cents - discount_cents - icms_deson_cents + additions_cents


def check(
    access_key: str,
    issuer_cnpj: str,
    recipient_document: str,
    products_total_cents: int,
    discount_cents: int,
    icms_deson_cents: int,
    additions_cents: int,
    invoice_total_cents: int,
) -> list[str]:
    """Check access key, documents, and MOC 7.0 W16-10 total over NF-e fields (nfeCheck.R3)."""
    issues: list[str] = []
    key_valid = nfe_key.is_valid(access_key)
    if not key_valid:
        issues.append("invalid_access_key")
    issuer_valid = cnpj.is_valid(issuer_cnpj)
    if not issuer_valid:
        issues.append("invalid_issuer_cnpj")
    if key_valid and issuer_valid:
        key_issuer = nfe_key.get_info(access_key).issuer
        canonical_issuer = cnpj.parse(issuer_cnpj)
        if key_issuer != canonical_issuer:
            issues.append("issuer_key_mismatch")
    if isinstance(recipient_document, str) and trim(recipient_document) != "":
        if not cpf.is_valid(recipient_document) and not cnpj.is_valid(recipient_document):
            issues.append("invalid_recipient_document")
    amounts_ok = (
        _is_non_negative_int(products_total_cents)
        and _is_non_negative_int(discount_cents)
        and _is_non_negative_int(icms_deson_cents)
        and _is_non_negative_int(additions_cents)
        and _is_non_negative_int(invoice_total_cents)
    )
    if not amounts_ok:
        issues.append("negative_amount")
    else:
        expected = products_total_cents - discount_cents - icms_deson_cents + additions_cents
        if invoice_total_cents != expected:
            issues.append("total_mismatch")
    return issues


def check_item(
    ncm_code: str,
    cfop_code: str,
    tax_situation: str,
    quantity: int,
    unit_price_cents: int,
    item_total_cents: int,
) -> list[str]:
    """Check NCM, CFOP, CST/CSOSN, and item total (`quantity * unit_price_cents`) (nfeCheck.R4)."""
    issues: list[str] = []
    if not ncm.is_valid(ncm_code):
        issues.append("invalid_ncm")
    if not cfop.is_valid(cfop_code):
        issues.append("invalid_cfop")
    if not cst.is_valid(tax_situation) and not csosn.is_valid(tax_situation):
        issues.append("invalid_tax_situation")
    amounts_ok = (
        _is_non_negative_int(quantity)
        and _is_non_negative_int(unit_price_cents)
        and _is_non_negative_int(item_total_cents)
    )
    if not amounts_ok:
        issues.append("negative_amount")
    elif quantity * unit_price_cents != item_total_cents:
        issues.append("item_total_mismatch")
    return issues
