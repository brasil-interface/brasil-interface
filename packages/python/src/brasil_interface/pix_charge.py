# Copyright 2023-2026 Pietro Bondioli
"""Pix charges: txids, the JSON body of a charge, and its last payment day (pixCharge.R1 to R19)."""

import re
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Final, NamedTuple

from brasil_interface import pix_key
from brasil_interface._holidays import Calendar, rows_for
from brasil_interface._isodate import LAST, iso_date, parse_day
from brasil_interface._normalise import bounded, trim
from brasil_interface._pix_fields import FieldReader, money, quote
from brasil_interface.errors import BrasilInterfaceError, ErrorKind, bad_argument

__all__ = [
    "DueChargeInput",
    "ImmediateChargeInput",
    "build_due",
    "build_immediate",
    "get_last_payment_date",
    "is_valid_txid",
]

_TXID: Final = re.compile(r"[0-9A-Za-z]{26,35}")  # pixCharge.R1
_SECONDS: Final = re.compile(r"[0-9]{1,10}")  # pixCharge.R8
_MAX_SECONDS: Final = 2_147_483_647  # pixCharge.R8
_DAYS: Final = re.compile(r"[0-9]{1,4}")  # pixCharge.R11
_HUNDRED: Final = 10_000  # 100 percent, in hundredths


@dataclass(frozen=True, slots=True)
class ImmediateChargeInput:
    """The fields `build_immediate` takes, all text. An absent optional field is None."""

    # The Pix key that receives (R4).
    receiver: str
    # The amount in reais, such as `37.00` (R5).
    amount: str
    # The CPF or CNPJ of the payer, masked or not (R6). Comes with `payer_name`.
    payer_tax_id: str | None = None
    # The name of the payer, up to 200 characters (R7).
    payer_name: str | None = None
    # The time to live in seconds (R8). Without it, one day.
    expiration: str | None = None
    # The text shown to the payer, up to 140 characters (R9).
    message: str | None = None


@dataclass(frozen=True, slots=True)
class DueChargeInput:
    """The fields `build_due` takes, all text. An absent optional field is None."""

    # The Pix key that receives (R4).
    receiver: str
    # The amount in reais, such as `123.45` (R5).
    amount: str
    # The due date, `YYYY-MM-DD` (R10).
    due_date: str
    # The CPF or CNPJ of the payer, masked or not (R6).
    payer_tax_id: str
    # The name of the payer, up to 200 characters (R7).
    payer_name: str
    # For how many days after the due date it can be paid (R11). Without it, 30.
    validity_days: str | None = None
    # `1` fixed amount, `2` percent (R12).
    fine_type: str | None = None
    fine_value: str | None = None
    # `1` to `8`: amount or percent, per day, month or year, in calendar or business days (R13).
    interest_type: str | None = None
    interest_value: str | None = None
    # `1` fixed amount, `2` percent (R14).
    rebate_type: str | None = None
    rebate_value: str | None = None
    # `1` and `2` until `discount_date`; `3` to `6` for each day of early payment (R15).
    discount_type: str | None = None
    discount_value: str | None = None
    # The last day of a discount of type `1` or `2`.
    discount_date: str | None = None
    # The text shown to the payer, up to 140 characters (R9).
    message: str | None = None


class _Pair(NamedTuple):
    """The type of a fine, interest, rebate or discount as written, and its value in hundredths."""

    kind: str
    value: int


class _Reader(FieldReader):
    """Reads the fields of a charge in declaration order, and fails at the first wrong one."""

    control = "pixCharge.R2"

    def __init__(self, fn: str, record: object) -> None:
        super().__init__(fn, "pixCharge.R3", record)

    def receiver(self) -> str:
        """Return the Pix key that receives, trimmed and in quotes (R4)."""
        key = self.required("receiver")
        if not pix_key.is_valid(key):
            self.fail("receiver", "pixCharge.R4")
        return quote(trim(key))

    def immediate_payer(self) -> str:
        """Return the `devedor` of an immediate charge, which may have none (R7)."""
        tax_id = self.optional("payerTaxId")
        document = None if tax_id is None else self.document(tax_id, "pixCharge.R6")
        name = self.optional("payerName")
        if document is None and name is None:
            return ""
        if document is None or name is None:
            self.fail("payerName", "pixCharge.R7")
        return self.payer(document, name)

    def payer(self, document: str, name: str) -> str:
        """Return the `devedor` object, with the comma before it (R7)."""
        nome = self.text("payerName", "pixCharge.R7", 200, name)
        return f',"devedor":{{{document},"nome":{nome}}}'

    def whole(self, name: str, rule: str, shape: re.Pattern[str], standard: int) -> int:
        """Return a whole number written in digits, or `standard` when it is absent."""
        text = self.optional(name)
        if text is None:
            return standard
        if shape.fullmatch(text) is None:
            self.fail(name, rule)
        return int(text)

    def pair(self, name: str, rule: str, kinds: str) -> _Pair | None:
        """Return the kind and value of a charge's fine, interest, rebate or discount, or None."""
        kind = self.optional(f"{name}Type")
        if kind is not None and not (len(kind) == 1 and kind in kinds):
            self.fail(f"{name}Type", rule)
        value = self.optional(f"{name}Value")
        if kind is None and value is None:
            return None
        if kind is None or value is None:
            self.fail(f"{name}Value", rule)
        return _Pair(kind, self.cents(f"{name}Value", rule, value))

    def end(self, key: str) -> str:
        """Return `chave`, the message as `solicitacaoPagador` if any, and the closing brace."""
        text = self.optional("message")
        tail = ""
        if text is not None:
            tail = ',"solicitacaoPagador":' + self.text("message", "pixCharge.R9", 140, text)
        return f',"chave":{key}{tail}}}'


def is_valid_txid(value: str) -> bool:
    """Return whether the value can be the txid of a charge: 26 to 35 letters and digits (R1).

    Spaces at the ends are trimmed. It never raises, whatever the value.
    """
    text = bounded(value)
    return text is not None and _TXID.fullmatch(text) is not None


def build_immediate(fields: ImmediateChargeInput) -> str:
    """Return the JSON body of an immediate charge, for `PUT /cob/{txid}` or `POST /cob` (R3).

    Nothing is sent: the caller's HTTP client sends it. Raises invalid_argument for the first field
    that is wrong, in declaration order.
    """
    read = _Reader("pixCharge.buildImmediate", fields)
    key = read.receiver()
    amount = read.cents("amount", "pixCharge.R5", read.required("amount"))
    payer = read.immediate_payer()
    seconds = read.whole("expiration", "pixCharge.R8", _SECONDS, 86_400)
    if not 1 <= seconds <= _MAX_SECONDS:
        read.fail("expiration", "pixCharge.R8")
    head = f'"calendario":{{"expiracao":{seconds}}}'
    return f'{{{head}{payer},"valor":{{"original":{money(amount)}}}{read.end(key)}'


def build_due(fields: DueChargeInput) -> str:
    """Return the JSON body of a charge with a due date, for `PUT /cobv/{txid}` (R3).

    Nothing is sent, and the function has no clock: the PSP refuses a due date in the past. The
    errors are those of `build_immediate`.
    """
    read = _Reader("pixCharge.buildDue", fields)
    key = read.receiver()
    amount = read.cents("amount", "pixCharge.R5", read.required("amount"))
    due_text = read.required("dueDate")
    due = parse_day(due_text)
    if due is None:
        read.fail("dueDate", "pixCharge.R10")
    document = read.document(read.required("payerTaxId"), "pixCharge.R6")
    payer = read.payer(document, read.required("payerName"))
    days = read.whole("validityDays", "pixCharge.R11", _DAYS, 30)
    fine = read.pair("fine", "pixCharge.R12", "12")
    interest = read.pair("interest", "pixCharge.R13", "12345678")
    rebate = read.pair("rebate", "pixCharge.R14", "12")
    if rebate is not None and rebate.value >= (amount if rebate.kind == "1" else _HUNDRED):
        read.fail("rebateValue", "pixCharge.R14")
    discount = read.pair("discount", "pixCharge.R15", "123456")
    if discount is not None and discount.value >= (amount if discount.kind in "134" else _HUNDRED):
        read.fail("discountValue", "pixCharge.R15")
    until = read.optional("discountDate")
    last = parse_day(until)
    fixed = discount is not None and discount.kind in "12"
    misplaced = (last is None or last > due) if fixed else until is not None
    if misplaced:
        read.fail("discountDate", "pixCharge.R15")
    values = f'"original":{money(amount)}'
    for name, pair in (("multa", fine), ("juros", interest), ("abatimento", rebate)):
        if pair is not None:
            values += f',"{name}":{{"modalidade":{pair.kind},"valorPerc":{money(pair.value)}}}'
    if discount is not None:
        value = f'"valorPerc":{money(discount.value)}'
        how = f'"descontoDataFixa":[{{"data":"{until}",{value}}}]' if fixed else value
        values += f',"desconto":{{"modalidade":{discount.kind},{how}}}'
    head = f'"calendario":{{"dataDeVencimento":"{due_text}","validadeAposVencimento":{days}}}'
    return f'{{{head}{payer},"valor":{{{values}}}{read.end(key)}'


def get_last_payment_date(
    due_date: str,
    validity_days: int,
    closed_days: Sequence[str],
    *,
    uf: str | None = None,
) -> str:
    """Return the last day a charge with a due date can be paid, as `YYYY-MM-DD` (R16).

    A due date that is not a business day moves to the next one. `validity_days` calendar days
    are counted from it, and the last day moves the same way. `closed_days` lists the holidays of
    the payer's city, which the library does not know; pass `[]` for none. `uf` adds the holidays
    of the state. Raises `invalid_input` for a bad due date, `invalid_argument` for bad
    `validity_days`, `closed_days` or `uf`, `unsupported` for a UF whose holidays are on hold,
    `out_of_range` past 9999-12-31.
    """
    fn = "pixCharge.getLastPaymentDate"
    calendar = Calendar(rows_for(fn, uf, "pixCharge.R17"))
    if type(validity_days) is not int or validity_days < 0:
        msg = "validityDays must be 0 or more"
        raise bad_argument(fn, "validityDays", "pixCharge.R18", msg)
    items = closed_days if isinstance(closed_days, (list, tuple)) else [None]
    closed = {parse_day(item) for item in items}
    if None in closed:
        msg = "closedDays must be a list of dates"
        raise bad_argument(fn, "closedDays", "pixCharge.R17", msg)
    due = parse_day(due_date)
    if due is None:
        msg = f"{fn}: the due date is not a real day"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, msg, rule="pixCharge.R18")

    def open_from(day: int) -> int:
        """Return the first day from `day` that is a business day and not a closed day."""
        while day <= LAST and (not calendar.business(day) or day in closed):
            day += 1
        return day

    last = open_from(open_from(due) + validity_days)
    if last > LAST:
        msg = f"{fn}: the last day is after 9999-12-31"
        raise BrasilInterfaceError(ErrorKind.OUT_OF_RANGE, fn, msg, rule="pixCharge.R19")
    return iso_date(last)
