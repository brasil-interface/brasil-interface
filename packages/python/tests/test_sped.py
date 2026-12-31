# Copyright 2023-2026 Pietro Bondioli
"""SPED: offline structural checker for pipe-delimited SPED EFD files (sped.R1 to R7)."""

from typing import cast

import pytest

from brasil_interface import BrasilInterfaceError, ErrorKind, sped
from brasil_interface.sped import SpedCheckResult, SpedIssue


def test_valid_minimal_file() -> None:
    """A balanced envelope with valid dates and counts returns valid=True."""
    content = (
        "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\n"
        "|9900|0000|1|\n"
        "|9900|9900|4|\n"
        "|9900|9990|1|\n"
        "|9900|9999|1|\n"
        "|9990|6|\n"
        "|9999|7|\n"
    )
    assert sped.check_structure(content) == SpedCheckResult(valid=True, line_count=7, issues=[])


def test_crlf_and_no_trailing_newline() -> None:
    """CRLF line endings and missing trailing newline are accepted."""
    content = "|0000|018|0|01062026|30062026|EMPRESA|\r\n|9999|2|"
    assert sped.check_structure(content) == SpedCheckResult(valid=True, line_count=2, issues=[])


def test_valid_leap_year_and_non_leap_year_dates() -> None:
    """Feb 29 is valid in a leap year and rejected in a non-leap year (sped.R7)."""
    leap = "|0000|018|0|29022024|29022024|EMPRESA|\n|9999|2|\n"
    assert sped.check_structure(leap).valid is True

    non_leap = "|0000|018|0|29022026|01032026|EMPRESA|\n|9999|2|\n"
    result = sped.check_structure(non_leap)
    assert result.valid is False
    assert result.issues == [
        SpedIssue(
            line=1,
            register="0000",
            code="invalid_date_range",
            message="invalid DT_INI or DT_FIN date",
        ),
    ]


def test_register_count_block9_count_and_line_count_mismatches() -> None:
    """Mismatched, non-numeric, or missing 9900/block/9999 counts are reported (sped.R4 to R6)."""
    content = (
        "|0000|018|0|01062026|30062026|EMPRESA|\n"
        "|9900|0000|1|\n"
        "|9900|9900|abc|\n"
        "|9990|99|\n"
        "|9999|99|\n"
    )
    assert sped.check_structure(content) == SpedCheckResult(
        valid=False,
        line_count=5,
        issues=[
            SpedIssue(
                line=3,
                register="9900",
                code="register_count_mismatch",
                message="register 9900 count mismatch: declared abc, actual 2",
            ),
            SpedIssue(
                line=4,
                register="9990",
                code="block9_count_mismatch",
                message="block 9 count mismatch: declared 99, actual 4",
            ),
            SpedIssue(
                line=5,
                register="9999",
                code="line_count_mismatch",
                message="line count mismatch: declared 99, actual 5",
            ),
            SpedIssue(
                line=0,
                register="9990",
                code="missing_register_count",
                message="missing 9900 count for register 9990",
            ),
            SpedIssue(
                line=0,
                register="9999",
                code="missing_register_count",
                message="missing 9900 count for register 9999",
            ),
        ],
    )


def test_block_closer_and_duplicate_9900_and_huge_declared_count() -> None:
    """Non-9 x990 mismatch, duplicate 9900, and oversized digit strings are handled."""
    huge = "9" * 5000
    content = (
        "|0000|018|0|01062026|30062026|EMPRESA|\n"
        "|0990|9|\n"
        "|9900|0000|1|\n"
        "|9900|0000|1|\n"
        "|9900|0990|1|\n"
        "|9900|9900|5|\n"
        f"|9900|9999|{huge}|\n"
        "|9999|8|\n"
    )
    assert sped.check_structure(content) == SpedCheckResult(
        valid=False,
        line_count=8,
        issues=[
            SpedIssue(
                line=2,
                register="0990",
                code="block_count_mismatch",
                message="block 0 count mismatch: declared 9, actual 2",
            ),
            SpedIssue(
                line=4,
                register="9900",
                code="duplicate_register_count",
                message="duplicate 9900 count for register 0000",
            ),
            SpedIssue(
                line=7,
                register="9900",
                code="register_count_mismatch",
                message=f"register 9999 count mismatch: declared {huge}, actual 1",
            ),
        ],
    )


def test_non_date_fields_and_short_0000_are_skipped() -> None:
    """Short 0000 records skip date checks and non-control registers are ignored."""
    content = "|0000|018|0|\n|C100|foo|\n|9999|3|\n"
    assert sped.check_structure(content) == SpedCheckResult(valid=True, line_count=3, issues=[])


def test_bad_framing_and_bad_register_and_missing_envelope() -> None:
    """Bad framing, invalid register codes, and missing envelope are reported (sped.R2, R3)."""
    content = "|\n|abcd|\n"
    assert sped.check_structure(content) == SpedCheckResult(
        valid=False,
        line_count=2,
        issues=[
            SpedIssue(
                line=1,
                register="",
                code="bad_framing",
                message="line must start and end with '|'",
            ),
            SpedIssue(
                line=2,
                register="abcd",
                code="bad_register",
                message="invalid register code: abcd",
            ),
            SpedIssue(
                line=1,
                register="",
                code="missing_opening",
                message="first line must be register 0000",
            ),
            SpedIssue(
                line=2,
                register="",
                code="missing_closing",
                message="last line must be register 9999",
            ),
        ],
    )


def test_dt_ini_after_dt_fin() -> None:
    """DT_INI after DT_FIN produces invalid_date_range (sped.R7)."""
    content = "|0000|018|0|30062026|01062026|EMPRESA|\n|9999|9|\n"
    result = sped.check_structure(content)
    assert result.issues == [
        SpedIssue(
            line=1,
            register="0000",
            code="invalid_date_range",
            message="DT_INI is after DT_FIN",
        ),
        SpedIssue(
            line=2,
            register="9999",
            code="line_count_mismatch",
            message="line count mismatch: declared 9, actual 2",
        ),
    ]


def test_missing_opening_and_closing_when_other_registers_present() -> None:
    """Opening and closing errors report the first and last parsed registers (sped.R3)."""
    content = "|C100|1|\n|C100|2|\n"
    result = sped.check_structure(content)
    assert result.issues == [
        SpedIssue(
            line=1,
            register="C100",
            code="missing_opening",
            message="first line must be register 0000",
        ),
        SpedIssue(
            line=2,
            register="C100",
            code="missing_closing",
            message="last line must be register 9999",
        ),
    ]


@pytest.mark.parametrize("value", ["", "   \n\t", None, 123])
def test_invalid_input_raises_r1(value: object) -> None:
    """Empty, whitespace-only, or non-string input raises invalid_input (sped.R1)."""
    with pytest.raises(BrasilInterfaceError) as ctx:
        sped.check_structure(cast("str", value))
    assert ctx.value.kind == ErrorKind.INVALID_INPUT
    assert ctx.value.function == "sped.checkStructure"
    assert ctx.value.rule == "sped.R1"
