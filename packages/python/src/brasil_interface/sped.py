# Copyright 2023-2026 Pietro Bondioli
"""SPED: offline structural checker for pipe-delimited SPED EFD files (sped.R1 to R7)."""

import datetime as dt
import re
from dataclasses import dataclass
from typing import Final

from brasil_interface._normalise import trim
from brasil_interface.errors import BrasilInterfaceError, ErrorKind

__all__ = ["SpedCheckResult", "SpedIssue", "check_structure"]

_REG_RE: Final = re.compile(r"[0-9A-Z]{4}")
_DIGITS_RE: Final = re.compile(r"[0-9]+")
_DATE8_RE: Final = re.compile(r"[0-9]{8}")
_MIN_FRAMED_LEN: Final = 2


@dataclass(frozen=True, slots=True)
class SpedIssue:
    """One structural issue found in a SPED EFD file."""

    line: int
    register: str
    code: str
    message: str


@dataclass(frozen=True, slots=True)
class SpedCheckResult:
    """Result of `check_structure`."""

    valid: bool
    line_count: int
    issues: list[SpedIssue]


def _require_text(fn: str, value: object) -> str:
    """Return value as a non-empty string, or raise invalid_input (sped.R1)."""
    if not isinstance(value, str) or not trim(value):
        raise BrasilInterfaceError(
            ErrorKind.INVALID_INPUT,
            fn,
            "SPED content must be a non-empty string",
            rule="sped.R1",
        )
    return value


def _field(fields: list[str], index: int) -> str:
    """Return the field at index, or empty string when out of range."""
    return fields[index] if index < len(fields) else ""


def _parse_declared(raw: str) -> int:
    """Return the non-negative integer in raw, or -1 if not valid ASCII digits."""
    if _DIGITS_RE.fullmatch(raw) is None:
        return -1
    try:
        return int(raw)
    except ValueError:
        return -1


def _parse_ddmmyyyy(raw: str) -> int | None:
    """Parse an 8-digit DDMMYYYY string into YYYYMMDD, or None if invalid."""
    try:
        day = dt.date(int(raw[4:8]), int(raw[2:4]), int(raw[0:2]))
    except ValueError:
        return None
    return day.year * 10000 + day.month * 100 + day.day


def _check_0000(line_no: int, fields: list[str], issues: list[SpedIssue]) -> None:
    """Validate DT_INI and DT_FIN in register 0000 (sped.R7)."""
    dt_ini_raw = _field(fields, 3)
    dt_fin_raw = _field(fields, 4)
    if _DATE8_RE.fullmatch(dt_ini_raw) is not None and _DATE8_RE.fullmatch(dt_fin_raw) is not None:
        ini = _parse_ddmmyyyy(dt_ini_raw)
        fin = _parse_ddmmyyyy(dt_fin_raw)
        if ini is None or fin is None:
            issues.append(
                SpedIssue(
                    line=line_no,
                    register="0000",
                    code="invalid_date_range",
                    message="invalid DT_INI or DT_FIN date",
                ),
            )
        elif ini > fin:
            issues.append(
                SpedIssue(
                    line=line_no,
                    register="0000",
                    code="invalid_date_range",
                    message="DT_INI is after DT_FIN",
                ),
            )


def _check_9900(
    line_no: int,
    fields: list[str],
    counts: dict[str, int],
    seen_9900: set[str],
    issues: list[SpedIssue],
) -> None:
    """Validate a 9900 register-count row and flag duplicates (sped.R6)."""
    target = _field(fields, 1)
    declared_raw = _field(fields, 2)
    if target in seen_9900:
        msg = f"duplicate 9900 count for register {target}"
        issues.append(SpedIssue(line_no, "9900", "duplicate_register_count", msg))
    else:
        seen_9900.add(target)
    actual = counts.get(target, 0)
    if _parse_declared(declared_raw) != actual:
        msg = f"register {target} count mismatch: declared {declared_raw}, actual {actual}"
        issues.append(SpedIssue(line_no, "9900", "register_count_mismatch", msg))


def _check_block_closer(
    line_no: int,
    reg: str,
    fields: list[str],
    block_counts: dict[str, int],
    issues: list[SpedIssue],
) -> None:
    """Validate an x990 block-closer line count (sped.R5)."""
    blk = reg[0]
    actual = block_counts.get(blk, 0)
    declared_raw = _field(fields, 1)
    if _parse_declared(declared_raw) != actual:
        code = "block9_count_mismatch" if reg == "9990" else "block_count_mismatch"
        msg = f"block {blk} count mismatch: declared {declared_raw}, actual {actual}"
        issues.append(SpedIssue(line_no, reg, code, msg))


def _check_rows(
    parsed: list[tuple[int, str, list[str]]],
    counts: dict[str, int],
    block_counts: dict[str, int],
    line_count: int,
    issues: list[SpedIssue],
) -> None:
    """Validate register 0000 dates, block closers, 9900 rows, and 9999 count (sped.R4 to R7)."""
    seen_9900: set[str] = set()
    for line_no, reg, fields in parsed:
        if reg == "0000":
            _check_0000(line_no, fields, issues)
        elif reg == "9900":
            _check_9900(line_no, fields, counts, seen_9900, issues)
        elif reg.endswith("990"):
            _check_block_closer(line_no, reg, fields, block_counts, issues)
        elif reg == "9999":
            declared_raw = _field(fields, 1)
            if _parse_declared(declared_raw) != line_count:
                msg = f"line count mismatch: declared {declared_raw}, actual {line_count}"
                issues.append(SpedIssue(line_no, "9999", "line_count_mismatch", msg))

    if counts.get("9900", 0) > 0:
        for reg in sorted(counts):
            if reg not in seen_9900:
                msg = f"missing 9900 count for register {reg}"
                issues.append(SpedIssue(0, reg, "missing_register_count", msg))


def check_structure(value: str) -> SpedCheckResult:
    """Check the envelope structure and line/register counts of a pipe-delimited SPED EFD file."""
    text = _require_text("sped.checkStructure", value)

    normalized = text.replace("\r\n", "\n")
    lines = normalized[:-1].split("\n") if normalized.endswith("\n") else normalized.split("\n")
    line_count = len(lines)
    issues: list[SpedIssue] = []
    counts: dict[str, int] = {}
    block_counts: dict[str, int] = {}
    parsed: list[tuple[int, str, list[str]]] = []

    for i, raw in enumerate(lines):
        line_no = i + 1
        if not raw.startswith("|") or not raw.endswith("|") or len(raw) < _MIN_FRAMED_LEN:
            issues.append(
                SpedIssue(line_no, "", "bad_framing", "line must start and end with '|'"),
            )
            continue
        fields = raw[1:-1].split("|")
        reg = fields[0]
        if _REG_RE.fullmatch(reg) is None:
            issues.append(
                SpedIssue(line_no, reg, "bad_register", f"invalid register code: {reg}"),
            )
            continue
        counts[reg] = counts.get(reg, 0) + 1
        blk = reg[0]
        block_counts[blk] = block_counts.get(blk, 0) + 1
        parsed.append((line_no, reg, fields))

    first = parsed[0] if parsed else None
    if first is None or first[0] != 1 or first[1] != "0000":
        issues.append(
            SpedIssue(
                line=1,
                register=first[1] if first is not None else "",
                code="missing_opening",
                message="first line must be register 0000",
            ),
        )
    last = parsed[-1] if parsed else None
    if last is None or last[0] != line_count or last[1] != "9999":
        issues.append(
            SpedIssue(
                line=line_count,
                register=last[1] if last is not None else "",
                code="missing_closing",
                message="last line must be register 9999",
            ),
        )

    _check_rows(parsed, counts, block_counts, line_count, issues)
    return SpedCheckResult(valid=len(issues) == 0, line_count=line_count, issues=issues)
