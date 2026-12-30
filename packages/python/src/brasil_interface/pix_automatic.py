# Copyright 2023-2026 Pietro Bondioli
"""Pix Automatico: recurrences, their charges and their notices (pixAutomatic.R1 to R16)."""

import re
from dataclasses import dataclass
from typing import Final

from brasil_interface._data import PIX_AUTOMATIC_CHOICES
from brasil_interface._isodate import parse_day
from brasil_interface._normalise import bounded, trim
from brasil_interface._pix_body import BodyReader, Node
from brasil_interface._pix_fields import FieldReader, money
from brasil_interface.errors import BrasilInterfaceError, ErrorKind
from brasil_interface.pix_charge import is_valid_txid

__all__ = [
    "ConfirmationInput",
    "RecurrenceIdInfo",
    "RecurrenceInput",
    "RecurrenceNotice",
    "RecurringChargeInput",
    "RecurringChargeNotice",
    "build_charge",
    "build_confirmation",
    "build_recurrence",
    "get_charges",
    "get_recurrence_info",
    "get_recurrences",
    "is_valid_recurrence_id",
]

_ID: Final = re.compile(r"R([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}")  # R1
_TIME: Final = re.compile(
    r"([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]"
    r"(?:\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])",
)  # R10
_ISPB: Final = re.compile(r"[0-9A-Z]{8}")  # R11
_LOCATION: Final = re.compile(r"[0-9]{1,16}")  # R8
_MAX_SAFE_INTEGER: Final = 9_007_199_254_740_991  # R8: the largest whole number a JSON reader keeps
_ACCOUNT_TYPES: Final = ("CORRENTE", "POUPANCA", "PAGAMENTO")  # R12


@dataclass(frozen=True, slots=True)
class RecurrenceIdInfo:
    """What a recurrence id says."""

    # Whether a charge can be tried again after its due date.
    allows_retry: bool
    # The ISPB of the institution that created it.
    ispb: str
    # The day it was created, `YYYY-MM-DD`.
    created_on: str


@dataclass(frozen=True, slots=True)
class RecurrenceInput:
    """The fields `build_recurrence` takes, all text. An absent optional field is None."""

    # The number of the contract, up to 35 characters (R4).
    contract: str
    # The CPF or CNPJ of the payer, masked or not (R4).
    payer_tax_id: str
    # The name of the payer, up to 140 characters (R4).
    payer_name: str
    # The first day, `YYYY-MM-DD` (R6).
    start_date: str
    # `SEMANAL`, `MENSAL`, `TRIMESTRAL`, `SEMESTRAL` or `ANUAL` (R5).
    frequency: str
    # `NAO_PERMITE` or `PERMITE_3R_7D` (R5).
    retry_policy: str
    # The last day (R6). Without it, there is no end.
    end_date: str | None = None
    # What is charged, up to 35 characters (R4).
    description: str | None = None
    # The fixed amount in reais (R7).
    amount: str | None = None
    # When the amount varies, the lowest maximum the payer can set (R7).
    minimum_amount: str | None = None
    # The number of the location, to show a QR code (R8).
    location: str | None = None
    # The txid of the charge that is paid when the payer authorises (R8).
    txid: str | None = None


@dataclass(frozen=True, slots=True)
class ConfirmationInput:
    """The fields `build_confirmation` takes, all text. An absent optional field is None."""

    # The recurrence id (R9).
    recurrence_id: str
    # When the request expires, such as `2026-01-31T23:59:59-03:00` (R10).
    expires_at: str
    # The CPF or CNPJ of the payer, masked or not (R11).
    payer_tax_id: str
    # The ISPB of the PSP of the payer (R11).
    ispb: str
    # The account of the payer (R11).
    account: str
    # The branch of the payer (R11).
    branch: str | None = None


@dataclass(frozen=True, slots=True)
class RecurringChargeInput:
    """The fields `build_charge` takes, all text. An absent optional field is None."""

    # The recurrence id (R9).
    recurrence_id: str
    # The amount in reais (R7).
    amount: str
    # The due date, `YYYY-MM-DD` (R6).
    due_date: str
    # The account that receives (R11).
    account: str
    # `CORRENTE`, `POUPANCA` or `PAGAMENTO` (R12).
    account_type: str
    # The branch that receives (R11).
    branch: str | None = None
    # `true` or `false`: move the due date to a business day (R13). Without it, `true`.
    adjust_to_business_day: str | None = None
    # The text shown to the payer, up to 140 characters (R4).
    message: str | None = None


@dataclass(frozen=True, slots=True)
class RecurrenceNotice:
    """A recurrence that changed."""

    recurrence_id: str
    # `CRIADA`, `APROVADA`, `REJEITADA`, `EXPIRADA`, `CANCELADA`, or a status the API adds later.
    status: str
    # The code of the rejection or cancellation, if any.
    reason_code: str | None
    reason: str | None


@dataclass(frozen=True, slots=True)
class RecurringChargeNotice:
    """A recurring charge that changed."""

    recurrence_id: str
    txid: str
    # `CRIADA`, `APROVADA`, `REJEITADA`, `EXPIRADA`, `CANCELADA`, or a status the API adds later.
    status: str
    amount: str | None
    # The code of the rejection or cancellation, if any.
    reason_code: str | None
    reason: str | None


class _Reader(FieldReader):
    """Reads the fields of a request in the order of its type, and fails at the first wrong one."""

    def __init__(self, fn: str, record: object) -> None:
        super().__init__(fn, "pixAutomatic.R3", record)

    def day(self, name: str, text: str) -> str:
        """Return a day that exists, `YYYY-MM-DD` (R6)."""
        if parse_day(text) is None:
            self.fail(name, "pixAutomatic.R6")
        return text

    def recurrence_id(self) -> str:
        """Return the recurrence id, trimmed, as `idRec` (R9)."""
        value = self.required("recurrenceId")
        if not is_valid_recurrence_id(value):
            self.fail("recurrenceId", "pixAutomatic.R9")
        return f'"idRec":"{trim(value)}"'

    def account(self) -> str:
        """Return the account as `conta` (R11)."""
        text = self.required("account")
        return f'"conta":{self.text("account", "pixAutomatic.R11", 20, text)}'

    def member(self, json_name: str, name: str, rule: str, limit: int) -> str:
        """Return `"json_name":"text",` with its comma, or nothing when the field is absent."""
        text = self.optional(name)
        if text is None:
            return ""
        return f'"{json_name}":{self.text(name, rule, limit, text)},'

    def value(self) -> str:
        """Return the `valor` of a recurrence, with its comma before it, or nothing (R7)."""
        fixed = self.optional("amount")
        amount = None if fixed is None else self.cents("amount", "pixAutomatic.R7", fixed)
        floor = self.optional("minimumAmount")
        if floor is None:
            return "" if amount is None else f',"valor":{{"valorRec":{money(amount)}}}'
        minimum = self.cents("minimumAmount", "pixAutomatic.R7", floor)
        if amount is not None:
            self.fail("minimumAmount", "pixAutomatic.R7")
        return f',"valor":{{"valorMinimoRecebedor":{money(minimum)}}}'


def is_valid_recurrence_id(value: object) -> bool:
    """Return whether the value is a well-formed recurrence id, `idRec` (R1), trimmed at the ends.

    It never raises, whatever the value.
    """
    match = _ID.fullmatch(bounded(value) or "")
    return (
        match is not None
        and parse_day(f"{match.group(3)}-{match.group(4)}-{match.group(5)}") is not None
    )


def get_recurrence_info(value: str) -> RecurrenceIdInfo:
    """Return what a recurrence id says: a retry, the ISPB and the creation day (R2).

    Raises invalid_input for an id that `is_valid_recurrence_id` refuses.
    """
    if not is_valid_recurrence_id(value):
        fn = "pixAutomatic.getRecurrenceInfo"
        msg = f"{fn}: not a recurrence id"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, fn, msg, rule="pixAutomatic.R1")
    recurrence = trim(value)
    return RecurrenceIdInfo(
        allows_retry=recurrence[1] == "R",
        ispb=recurrence[2:10],
        created_on=f"{recurrence[10:14]}-{recurrence[14:16]}-{recurrence[16:18]}",
    )


def build_recurrence(fields: RecurrenceInput) -> str:
    """Return the JSON body that creates a recurrence, for `POST /rec` of the Pix API (R3).

    Nothing is sent: the caller's HTTP client sends it. Raises invalid_argument for the first field
    that is wrong, in declaration order.
    """
    read = _Reader("pixAutomatic.buildRecurrence", fields)
    contract = read.text("contract", "pixAutomatic.R4", 35, read.required("contract"))
    document = read.document(read.required("payerTaxId"), "pixAutomatic.R4")
    name = read.text("payerName", "pixAutomatic.R4", 140, read.required("payerName"))
    start = read.day("startDate", read.required("startDate"))
    frequency = read.choice(
        "frequency",
        "pixAutomatic.R5",
        PIX_AUTOMATIC_CHOICES["frequency"],
        read.required("frequency"),
    )
    policy = read.choice(
        "retryPolicy",
        "pixAutomatic.R5",
        PIX_AUTOMATIC_CHOICES["retryPolicy"],
        read.required("retryPolicy"),
    )
    end = read.optional("endDate")
    end_member = ""
    if end is not None:
        if read.day("endDate", end) < start:
            read.fail("endDate", "pixAutomatic.R6")
        end_member = f'"dataFinal":"{end}",'
    about = read.optional("description")
    obj = ""
    if about is not None:
        obj = f',"objeto":{read.text("description", "pixAutomatic.R4", 35, about)}'
    value = read.value()
    location = read.optional("location")
    loc = ""
    if location is not None:
        if _LOCATION.fullmatch(location) is None or int(location) > _MAX_SAFE_INTEGER:
            read.fail("location", "pixAutomatic.R8")
        loc = f',"loc":{int(location)}'
    txid = read.optional("txid")
    journey = ""
    if txid is not None:
        if not (is_valid_txid(txid) and trim(txid) == txid):
            read.fail("txid", "pixAutomatic.R8")
        journey = f',"ativacao":{{"dadosJornada":{{"txid":"{txid}"}}}}'
    link = f'"vinculo":{{"contrato":{contract},"devedor":{{{document},"nome":{name}}}{obj}}}'
    calendar = f'"calendario":{{"dataInicial":"{start}",{end_member}"periodicidade":"{frequency}"}}'
    policy_member = f'"politicaRetentativa":"{policy}"'
    return f"{{{link},{calendar}{value},{policy_member}{loc}{journey}}}"


def build_confirmation(fields: ConfirmationInput) -> str:
    """Return the JSON body that asks the payer to confirm a recurrence, for `POST /solicrec` (R3).

    Nothing is sent. The errors are those of `build_recurrence`.
    """
    read = _Reader("pixAutomatic.buildConfirmation", fields)
    recurrence = read.recurrence_id()
    expires_at = read.required("expiresAt")
    match = _TIME.fullmatch(expires_at)
    if match is None or parse_day(match.group(1)) is None:
        read.fail("expiresAt", "pixAutomatic.R10")
    document = read.document(read.required("payerTaxId"), "pixAutomatic.R11")
    ispb = read.required("ispb")
    if _ISPB.fullmatch(ispb) is None:
        read.fail("ispb", "pixAutomatic.R11")
    account = read.account()
    branch = read.member("agencia", "branch", "pixAutomatic.R11", 4)
    calendar = f'"calendario":{{"dataExpiracaoSolicitacao":"{expires_at}"}}'
    payer = f"{branch}{account},{document}"
    return f'{{{recurrence},{calendar},"destinatario":{{{payer},"ispbParticipante":"{ispb}"}}}}'


def build_charge(fields: RecurringChargeInput) -> str:
    """Return the JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` (R3).

    Nothing is sent. The errors are those of `build_recurrence`.
    """
    read = _Reader("pixAutomatic.buildCharge", fields)
    recurrence = read.recurrence_id()
    amount = money(read.cents("amount", "pixAutomatic.R7", read.required("amount")))
    due_date = read.day("dueDate", read.required("dueDate"))
    account = read.account()
    kind = read.choice(
        "accountType",
        "pixAutomatic.R12",
        _ACCOUNT_TYPES,
        read.required("accountType"),
    )
    branch = read.member("agencia", "branch", "pixAutomatic.R11", 4)
    flag = read.optional("adjustToBusinessDay")
    adjust = read.choice(
        "adjustToBusinessDay",
        "pixAutomatic.R13",
        ("true", "false"),
        "true" if flag is None else flag,
    )
    message = read.member("infoAdicional", "message", "pixAutomatic.R4", 140)
    start = f"{{{recurrence},{message}"
    middle = f'"calendario":{{"dataDeVencimento":"{due_date}"}},"valor":{{"original":{amount}}}'
    receiver = f'"recebedor":{{{branch}{account},"tipoConta":"{kind}"}}'
    return f'{start}{middle},"ajusteDiaUtil":{adjust},{receiver}}}'


def _notice(read: BodyReader, node: Node) -> RecurrenceNotice:
    """Return the fields both notices have. The reason is `rejeicao`, else `cancelamento` (R14)."""
    end = read.child(node, "encerramento")
    why = read.child(end, "rejeicao") or read.child(end, "cancelamento")
    return RecurrenceNotice(
        recurrence_id=read.text(node, "idRec"),
        status=read.text(node, "status"),
        reason_code=read.optional(why, "codigo"),
        reason=read.optional(why, "descricao"),
    )


def get_recurrences(body: str) -> list[RecurrenceNotice]:
    """Return the recurrences of a notification, in order (R15).

    A notification does not prove the payment: what `pixPayment.get_payments` says applies. Raises
    invalid_input for a body that is not the JSON of a recurrence notification.
    """
    read = BodyReader("pixAutomatic.getRecurrences", "pixAutomatic.R14")
    items = read.items(read.parse(body), "recs", "pixAutomatic.R15")
    if items is None:
        read.fail("recs", "pixAutomatic.R15")
    return [_notice(read, item) for item in items]


def get_charges(body: str) -> list[RecurringChargeNotice]:
    """Return the recurring charges of a notification, in order (R16).

    The errors are those of `get_recurrences`.
    """
    read = BodyReader("pixAutomatic.getCharges", "pixAutomatic.R14")
    items = read.items(read.parse(body), "cobsr", "pixAutomatic.R16")
    if items is None:
        read.fail("cobsr", "pixAutomatic.R16")
    charges: list[RecurringChargeNotice] = []
    for item in items:
        notice = _notice(read, item)
        charges.append(
            RecurringChargeNotice(
                notice.recurrence_id,
                read.text(item, "txid"),
                notice.status,
                read.optional_amount(read.child(item, "valor"), "original"),
                notice.reason_code,
                notice.reason,
            ),
        )
    return charges
