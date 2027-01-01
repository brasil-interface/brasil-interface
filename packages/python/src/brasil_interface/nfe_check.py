# Copyright 2023-2026 Pietro Bondioli
"""Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to nfeCheck.R4)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface import cfop, cnpj, cpf, csosn, cst, ncm, nfe_key
from brasil_interface._normalise import trim
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

__all__ = [
    "NfeCheckInput",
    "NfeCheckItemInput",
    "check",
    "check_item",
    "expected_total",
]

_ITEM_SCALE: Final = 1_000_000_000_000  # 10^12 (10^4 * 10^10 / 10^2)
_DECIMAL_RE: Final = re.compile(r"([0-9]+)(?:\.([0-9]+))?")


@dataclass(frozen=True, slots=True)
class NfeCheckInput:
    """Already-read header fields of an NF-e, for `check`."""

    access_key: str
    issuer_cnpj: str
    recipient_document: str
    products_total_cents: int
    discount_cents: int
    icms_deson_cents: int
    additions_cents: int
    invoice_total_cents: int


@dataclass(frozen=True, slots=True)
class NfeCheckItemInput:
    """Already-read fields of one NF-e item, for `check_item`."""

    ncm_code: str
    cfop_code: str
    tax_situation: str
    quantity: str
    unit_price: str
    item_total_cents: int


def _is_non_negative_int(value: object) -> bool:
    """Return whether `value` is a non-negative integer (excluding bool)."""
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def expected_total(
    products_total_cents: int,
    discount_cents: int,
    icms_deson_cents: int,
    additions_cents: int,
) -> int:
    """Compute expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, R2).

    Does not apply the three official W16-10 exceptions (direct billing of new vehicles,
    imports with CFOP 3xxx, NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot`
    with IBS/CBS/IS).
    """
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


def _require_record(fields: object, record: type, function: str, rule: str) -> None:
    if not isinstance(fields, record):
        raise bad_argument(function, "fields", rule, f"fields must be an {record.__name__}")


def _is_recipient_ok(value: object) -> bool:
    """Return whether a recipient is a CPF, a CNPJ or empty; what is not text counts as empty."""
    if not isinstance(value, str) or not trim(value):
        return True
    return cpf.is_valid(value) or cnpj.is_valid(value)


def check(fields: NfeCheckInput) -> list[str]:
    """Check access key, documents, and MOC 7.0 W16-10 total over NF-e fields (nfeCheck.R3).

    Does not apply the three official W16-10 exceptions (direct billing of new vehicles,
    imports with CFOP 3xxx, NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot`
    with IBS/CBS/IS).
    """
    _require_record(fields, NfeCheckInput, "nfeCheck.check", "nfeCheck.R3")
    issues: list[str] = []
    key_valid = nfe_key.is_valid(fields.access_key)
    if not key_valid:
        issues.append("invalid_access_key")
    issuer_valid = cnpj.is_valid(fields.issuer_cnpj)
    if not issuer_valid:
        issues.append("invalid_issuer_cnpj")
    if key_valid and issuer_valid:
        key_issuer = nfe_key.get_info(fields.access_key).issuer
        canonical_issuer = cnpj.parse(fields.issuer_cnpj)
        if key_issuer != canonical_issuer:
            issues.append("issuer_key_mismatch")
    if not _is_recipient_ok(fields.recipient_document):
        issues.append("invalid_recipient_document")
    amounts_ok = (
        _is_non_negative_int(fields.products_total_cents)
        and _is_non_negative_int(fields.discount_cents)
        and _is_non_negative_int(fields.icms_deson_cents)
        and _is_non_negative_int(fields.additions_cents)
        and _is_non_negative_int(fields.invoice_total_cents)
    )
    if not amounts_ok:
        issues.append("negative_amount")
    else:
        expected = (
            fields.products_total_cents
            - fields.discount_cents
            - fields.icms_deson_cents
            + fields.additions_cents
        )
        if fields.invoice_total_cents != expected:
            issues.append("total_mismatch")
    return issues


def _parse_decimal_scaled(value: object, max_int: int, max_frac: int) -> int | None:
    """Parse non-negative ASCII decimal `value` scaled by `10**max_frac`, or None if invalid."""
    if not isinstance(value, str):
        return None
    match = _DECIMAL_RE.fullmatch(trim(value))
    if match is None:
        return None
    int_part = match.group(1)
    frac_part = match.group(2) or ""
    if len(int_part) > max_int or len(frac_part) > max_frac:
        return None
    return int(int_part + frac_part.ljust(max_frac, "0"))


def _round_half_even_div(numerator: int, denom: int) -> int:
    """Divide non-negative integers `numerator / denom` with round-half-to-even."""
    q, r = divmod(numerator, denom)
    twice = r * 2
    if twice > denom or (twice == denom and q % 2 != 0):
        q += 1
    return q


def check_item(fields: NfeCheckItemInput) -> list[str]:
    """Check NCM, CFOP, CST/CSOSN, and item total (`qCom * vUnCom`, I11-10) (nfeCheck.R4)."""
    _require_record(fields, NfeCheckItemInput, "nfeCheck.checkItem", "nfeCheck.R4")
    issues: list[str] = []
    if not ncm.is_valid(fields.ncm_code):
        issues.append("invalid_ncm")
    if not cfop.is_valid(fields.cfop_code):
        issues.append("invalid_cfop")
    if not cst.is_valid(fields.tax_situation) and not csosn.is_valid(fields.tax_situation):
        issues.append("invalid_tax_situation")
    q_scaled = _parse_decimal_scaled(fields.quantity, 11, 4)
    u_scaled = _parse_decimal_scaled(fields.unit_price, 11, 10)
    if q_scaled is None or u_scaled is None or not _is_non_negative_int(fields.item_total_cents):
        issues.append("invalid_amount")
    else:
        expected_cents = _round_half_even_div(q_scaled * u_scaled, _ITEM_SCALE)
        diff = expected_cents - fields.item_total_cents
        if diff > 1 or diff < -1:
            issues.append("item_total_mismatch")
    return issues
