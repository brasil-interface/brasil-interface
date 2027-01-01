# Copyright 2023-2026 Pietro Bondioli
"""What the conventions ask of every function when an argument is wrong (C-ERR-3)."""

import copy
import json
from collections.abc import Iterator
from typing import Any

import pytest

from brasil_interface import BrasilInterfaceError
from brasil_interface._registry import REGISTRY
from tests.test_conformance import RUN, load_cases, repo_root

BAD_VALUES: tuple[object, ...] = (None, True, 1.5, -1, 10**17, "", "\ud800", "x" * 5000, {}, [1])

# The first case of each function that takes an argument and returns something.
FIRST: dict[str, dict[str, Any]] = {}
for _case in load_cases():
    if _case["args"] and "returns" in _case["expect"]:
        FIRST.setdefault(_case["fn"], _case)


def arguments(fn: str) -> Iterator[tuple[str, tuple[int] | tuple[int, str]]]:
    """Yield the name and the place of each argument, and of each field of a record."""
    domain, op = fn.split(".")
    path = repo_root() / "spec" / "domains" / domain / "contract.json"
    contract = json.loads(path.read_text())
    args = FIRST[fn]["args"]
    for index, param in enumerate(contract["functions"][op]["params"][: len(args)]):
        yield param["name"], (index,)
        if isinstance(args[index], dict):
            for name in contract["types"][param["type"].removeprefix("record<").rstrip(">?")]:
                yield name, (index, name)


def failure(
    fn: str,
    place: tuple[int] | tuple[int, str],
    bad: object,
) -> BrasilInterfaceError | None:
    """Call a function as in its first case, with one bad value. Return its error, if any."""
    args = copy.deepcopy(FIRST[fn]["args"])
    parent = args[place[0]] if len(place) > 1 else args
    parent[place[-1]] = bad
    try:
        REGISTRY[fn].call(args, FIRST[fn].get("options") or {})
    except BrasilInterfaceError as error:
        return error
    return None


@pytest.mark.parametrize("fn", sorted(FIRST))
def test_a_bad_value_names_the_function_the_field_and_a_rule(fn: str) -> None:
    """Only the library's own error leaves a function, with the five fields of C-ERR-3."""
    places = dict(arguments(fn))
    for name, place in places.items():
        # In a record, a field may be wrong only because of another (a fine type without a value).
        names = {name} if len(place) == 1 else set(places)
        for bad in BAD_VALUES:
            if bad == {} and len(place) == 1:
                continue  # an empty record: the error names its first missing field
            error = failure(fn, place, bad)
            if error is not None:
                assert error.function == fn, (name, bad)
                checked = {
                    "kind": error.kind,
                    "message": error.message,
                    "rule": error.rule,
                    "field": error.field,
                }
                assert RUN.misshapen(checked, names) is None, (name, bad)
