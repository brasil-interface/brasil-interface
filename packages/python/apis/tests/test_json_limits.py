# Copyright 2023-2026 Pietro Bondioli
"""The checks of a JSON body before it is parsed (DEC-800, DEC-801)."""

import sys

import pytest

from brasil_interface_apis._number import JsonNumber, json_of


@pytest.mark.parametrize(
    "body",
    [
        "[" * 100 + "]" * 100,
        "[" + "[]," * 101 + "1]",
        '["' + "[" * 101 + '"]',
        '["\\"' + "[" * 101 + '\\\\"]',
        "[" + "9" * 10000 + "]",
        '["' + "9" * 10001 + '"]',
        '["\\ud83d\\uDE00"]',
        '["\\\\ud800"]',
        '["\\uD7ff"]',
    ],
)
def test_a_body_within_the_limits_is_read(body: str) -> None:
    """100 levels, 10 000 characters of a number, and brackets, digits and pairs in a string."""
    assert json_of(body) is not None


@pytest.mark.parametrize(
    "body",
    [
        "[" * 101 + "]" * 101,
        '{"a":' * 101 + "1" + "}" * 101,
        "[" + "9" * 10001 + "]",
        "9" * 10001,
        '["' + "9" * 10001 + '",' + "9" * 10001 + "]",
        "[" + "9" * 10001 + ',"a"]',
        '["\\ud800"]',
        '["\\uDC00"]',
        '["\\ude00\\ud83d"]',
        '["\\ud83dx"]',
        '["\\uD83D\\u0041"]',
        '["\\n\\ud83d\\ud83d"]',
        '"abc',
        '"abc\\',
        "",
    ],
)
def test_any_other_body_is_not_json(body: str) -> None:
    """A body over a limit, with a lone surrogate, or cut short."""
    assert json_of(body) is None


def test_a_long_integer_is_its_text_whatever_limit_the_program_sets() -> None:
    """int() refuses a text over the limit of the interpreter, which a program can lower to 640."""
    before = sys.get_int_max_str_digits()
    sys.set_int_max_str_digits(640)
    try:
        assert json_of("9" * 640) == int("9" * 640)
        assert json_of("9" * 641) == JsonNumber("9" * 641)
    finally:
        sys.set_int_max_str_digits(before)
