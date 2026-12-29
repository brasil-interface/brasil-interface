# Copyright 2023-2026 Pietro Bondioli
"""Fields of a Pix request, shared by pixCharge, pixPayment and pixAutomatic (internal)."""

import dataclasses
import re
from collections.abc import Sequence
from typing import Final, NoReturn

from brasil_interface import cnpj, cpf
from brasil_interface._json import camel
from brasil_interface.errors import bad_argument

_MONEY: Final = re.compile(r"(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?")  # pixCharge.R5
_LONE_SURROGATE: Final = re.compile(r"[\ud800-\udfff]")  # not UTF-8, so not text (DEC-414)
_CONTROL: Final = re.compile(r"[\x00-\x1f\x7f-\x9f]")  # pixCharge.R2


def quote(text: str) -> str:
    r"""Return the text as a JSON string, with a backslash before each quote and backslash (R3)."""
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def money(value: int) -> str:
    """Return hundredths as a JSON string with two places, such as `"37.00"`."""
    digits = str(value).zfill(3)
    return f'"{digits[:-2]}.{digits[-2:]}"'


def hundredths(text: str) -> int | None:
    """Return an amount above zero in hundredths (R5), or None."""
    match = _MONEY.fullmatch(text)
    if match is None:
        return None
    whole, places = match.group(1), match.group(2) or ""
    return int(whole + places.ljust(2, "0")) or None


class FieldReader:
    """Reads the fields of a request in declaration order, and fails at the first wrong one.

    `shape` is the rule of a field that is missing or is not text. `control` is the rule a control
    character breaks, when it is not the rule of the field.
    """

    control: str | None = None

    def __init__(self, fn: str, shape: str, record: object) -> None:
        if not dataclasses.is_dataclass(record) or isinstance(record, type):
            raise bad_argument(fn, "fields", shape, "fields must be a record")
        self._fn = fn
        self._shape = shape
        self._given = {camel(f.name): getattr(record, f.name) for f in dataclasses.fields(record)}

    def fail(self, name: str, rule: str) -> NoReturn:
        """Raise invalid_argument for a field that is wrong, by its spec name and rule."""
        raise bad_argument(self._fn, name, rule, f"bad {name}")

    def optional(self, name: str) -> str | None:
        """Return the text of a field, or None when it is absent."""
        value = self._given[name]
        if value is None:
            return None
        if not isinstance(value, str):
            self.fail(name, self._shape)
        return value

    def required(self, name: str) -> str:
        """Return the text of a field that must be there."""
        text = self.optional(name)
        if text is None:
            self.fail(name, self._shape)
        return text

    def cents(self, name: str, rule: str, text: str) -> int:
        """Return an amount above zero in hundredths, or raise `rule`."""
        value = hundredths(text)
        if value is None:
            self.fail(name, rule)
        return value

    def text(self, name: str, rule: str, limit: int, text: str) -> str:
        """Return a text of 1 to `limit` characters, in quotes, with no control character (R2)."""
        if _LONE_SURROGATE.search(text):
            self.fail(name, self._shape)
        if not 1 <= len(text) <= limit:
            self.fail(name, rule)
        if _CONTROL.search(text):
            self.fail(name, self.control or rule)
        return quote(text)

    def document(self, tax_id: str, rule: str) -> str:
        """Return the `cpf` or `cnpj` member of the payer, without the mask (R6)."""
        if cpf.is_valid(tax_id):
            return f'"cpf":"{cpf.parse(tax_id)}"'
        if not cnpj.is_valid(tax_id):
            self.fail("payerTaxId", rule)
        return f'"cnpj":"{cnpj.parse(tax_id)}"'

    def choice(self, name: str, rule: str, codes: Sequence[str], text: str) -> str:
        """Return the text when it is one of the codes, or raise `rule`."""
        if text not in codes:
            self.fail(name, rule)
        return text
