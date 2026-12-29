"""Reference answer for cteKey.build and mdfeKey.build (rules R5, R6 and R11 to R17, and mdfeKey.R18).

R14 asks the cnpj and cpf contracts whether the issuer is valid, so the caller passes that check in.
"""

import re
from collections.abc import Callable
from typing import Any, cast

from norm import RefError

type Status = Callable[[str, str], tuple[str, str | None]]  # (domain, value) -> (canonical value, failure)

UF_CODES = frozenset(  # R12
    [
        "11",
        "12",
        "13",
        "14",
        "15",
        "16",
        "17",
        "21",
        "22",
        "23",
        "24",
        "25",
        "26",
        "27",
        "28",
        "29",
        "31",
        "32",
        "33",
        "35",
        "41",
        "42",
        "43",
        "50",
        "51",
        "52",
        "53",
    ]
)
YEAR_MONTH = re.compile(r"20([0-9]{2})-(0[1-9]|1[0-2])")  # R13
FIRST_YEAR = {"cteKey": 9, "mdfeKey": 12}  # R13, the two digits of the year
EMISSION_TYPES = {"57": "134578", "64": "1278", "67": "1578", "58": "123"}  # R16
MDFE_MODEL = "58"  # mdfeKey.R5
MODELS = {"57", "64", "67"}  # cteKey.R5
PERSON_SERIES = re.compile(r"9[2-6][0-9]")  # mdfeKey.R18
CPF_PADDING = "000"  # R14
ISSUER_LENGTH = 14


def bad() -> RefError:
    """Return the error of any bad field."""
    return RefError(kind="invalid_argument")


def issuer_of(raw: str, status: Status) -> str:
    """R14: the 14 characters of a valid CNPJ, or of a valid CPF with three zeros on the left."""
    cnpj, failure = status("cnpj", raw)
    if failure is None and cnpj.strip("0"):
        return cnpj
    padded = len(raw) == ISSUER_LENGTH and raw.startswith(CPF_PADDING) and raw.isdigit()
    cpf, failure = status("cpf", raw.removeprefix(CPF_PADDING) if padded else raw)
    if failure is not None:
        raise bad()
    return CPF_PADDING + cpf


def digits_of(raw: str, size: int) -> str:
    """R15: 1 to `size` ASCII digits, padded with zeros on the left."""
    if not re.fullmatch(rf"[0-9]{{1,{size}}}", raw):
        raise bad()
    return raw.rjust(size, "0")


def series_fits(series: str, emission_type: str, *, company: bool) -> bool:
    """mdfeKey.R18: 920 to 969 is for a person, who takes another series only in the emission type 3."""
    if PERSON_SERIES.fullmatch(series):
        return not company
    return company or emission_type == "3"


def check_digit(body: str) -> str:
    """R6: weights 2 to 9 from the right over the ASCII code minus 48; a remainder of 0 or 1 gives 0."""
    r = sum((ord(c) - ord("0")) * (2 + i % 8) for i, c in enumerate(reversed(body))) % 11
    return "0" if r in (0, 1) else str(11 - r)


def build(domain: str, fields: object, status: Status) -> str:
    """Return the key of the fields, or raise for the first one that is wrong (R11)."""
    names = ["uf", "yearMonth", "issuer", "series", "number", "emissionType", "numericCode"]
    if domain == "cteKey":
        names.insert(3, "model")
    if not isinstance(fields, dict) or set(cast("dict[str, Any]", fields)) != set(names):
        raise bad()
    f = cast("dict[str, Any]", fields)
    if not all(isinstance(v, str) for v in f.values()):
        raise bad()
    ym = YEAR_MONTH.fullmatch(f["yearMonth"])
    model = f.get("model", MDFE_MODEL)
    number = digits_of(f["number"], 9)
    if (
        f["uf"] not in UF_CODES
        or not ym
        or int(ym[1]) < FIRST_YEAR[domain]
        or model not in (MODELS if domain == "cteKey" else {MDFE_MODEL})
        or not number.strip("0")
        or len(f["emissionType"]) != 1
        or f["emissionType"] not in EMISSION_TYPES[model]
        or not re.fullmatch(r"[0-9]{8}", f["numericCode"])
    ):
        raise bad()
    issuer = issuer_of(f["issuer"], status)
    series = digits_of(f["series"], 3)
    company = status("cnpj", f["issuer"])[1] is None
    if domain == "mdfeKey" and not series_fits(series, f["emissionType"], company=company):
        raise bad()
    body = (
        f["uf"]
        + ym[1]
        + ym[2]
        + issuer
        + model
        + series
        + number
        + f["emissionType"]
        + f["numericCode"]
    )
    return body + check_digit(body)


def answer(case: dict[str, Any], status: Status) -> dict[str, object] | None:
    """Answer one build case with `returns` or with the error kind it raises; None for another function."""
    domain, op = case["fn"].split(".")
    if op != "build":
        return None
    try:
        return {"returns": build(domain, case["args"][0], status)}
    except RefError as e:
        return {"error": {"kind": e.kind}}
