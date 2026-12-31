# Copyright 2023-2026 Pietro Bondioli
"""JSON to records and records to JSON for the eval adapter (C-NAME-5)."""

import dataclasses
import inspect
import re
from typing import TYPE_CHECKING, Any, cast, get_args, get_type_hints

from brasil_interface_apis.errors import bad_argument

if TYPE_CHECKING:
    from collections.abc import Sequence


def snake(name: str) -> str:
    """Return a lowerCamel name as snake_case: `entityCode` gives `entity_code`."""
    return re.sub(r"[A-Z]", lambda m: "_" + m.group(0).lower(), name)


def camel(name: str) -> str:
    """Return a snake_case name as lowerCamel: `class_code` gives `classCode`."""
    head, *rest = name.split("_")
    return head + "".join(part.capitalize() for part in rest)


def _records(fn: str, hint: object, value: object) -> object:
    """Return the records of a `list[Record] | None` field, or the value itself for any other."""
    if not isinstance(value, list):
        return value
    items = cast("list[object]", value)
    for member in get_args(hint):
        for item in get_args(member):
            if dataclasses.is_dataclass(item):
                return [record(fn, cast("type[object]", item), v) for v in items]
    return items


def record[T](fn: str, cls: type[T], value: object) -> T:
    """Return the record of a JSON object, or the value itself when it is not one.

    A key the record does not declare is invalid_argument (C-OPT-1).
    """
    if not isinstance(value, dict):
        return cast("T", value)
    given = cast("dict[str, Any]", value)
    params = inspect.signature(cls).parameters
    declared = {camel(name) for name in params}
    for key in given:
        if key not in declared:
            raise bad_argument(fn, key, "C-OPT-1", f"unknown field {key}")
    hints = get_type_hints(cls)
    fields = {snake(k): _records(fn, hints[snake(k)], v) for k, v in given.items()}
    for name, param in params.items():
        if param.default is inspect.Parameter.empty:
            # The library refuses a missing required field in its own order.
            fields.setdefault(name, None)
    return cls(**fields)


def to_json(value: object) -> object:
    """Turn records into lowerCamel objects (C-NAME-5) and tuples into lists."""
    if dataclasses.is_dataclass(value):
        return {camel(f.name): to_json(getattr(value, f.name)) for f in dataclasses.fields(value)}
    if isinstance(value, tuple | list):
        return [to_json(v) for v in cast("Sequence[object]", value)]
    return value
