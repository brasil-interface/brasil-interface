# Copyright 2023-2026 Pietro Bondioli
"""Reads the JSON body of a Pix API notification (internal). Every wrong shape is invalid_input."""

import json
import re
from typing import Final, NoReturn, cast

from brasil_interface.errors import BrasilInterfaceError, ErrorKind

_AMOUNT: Final = re.compile(r"[0-9]{1,10}\.[0-9]{2}")  # pixPayment.R5, pixAutomatic.R16

_MAX_BODY: Final = 1_000_000  # pixPayment.R5, pixAutomatic.R14: code points, before parsing

Node = dict[str, object]  # a JSON object of the body


def _refuse(constant: str) -> NoReturn:
    """Refuse NaN and Infinity, which RFC 8259 does not have."""
    msg = f"{constant} is not JSON"
    raise ValueError(msg)


class BodyReader:
    """Reads a notification in order, and fails at the first wrong shape with its rule."""

    def __init__(self, fn: str, rule: str) -> None:
        self._fn = fn
        self._rule = rule

    def fail(self, what: str, rule: str | None = None) -> NoReturn:
        """Raise invalid_input for a part of the body that is wrong, by its rule."""
        msg = f"{self._fn}: bad {what}"
        raise BrasilInterfaceError(ErrorKind.INVALID_INPUT, self._fn, msg, rule=rule or self._rule)

    def parse(self, body: object) -> Node:
        """Return the object of a body that is JSON text, with or without spaces around it."""
        if not isinstance(body, str) or len(body) > _MAX_BODY:
            self.fail("body")
        try:
            value: object = json.loads(body, parse_constant=_refuse)
        except (ValueError, RecursionError):
            self.fail("body")
        return self.as_node(value, "body")

    def as_node(self, value: object, what: str) -> Node:
        """Return the value when it is a JSON object."""
        if not isinstance(value, dict):
            self.fail(what)
        return cast("Node", value)

    def child(self, node: Node, name: str) -> Node:
        """Return the object inside `node`, empty when it is absent."""
        value = node.get(name)
        return {} if value is None else self.as_node(value, name)

    def items(self, node: Node, name: str, rule: str) -> list[Node] | None:
        """Return the objects of a list, or None when it is absent. Not a list breaks `rule`."""
        value = node.get(name)
        if value is None:
            return None
        if not isinstance(value, list):
            self.fail(name, rule)
        return [self.as_node(item, name) for item in cast("list[object]", value)]

    def optional(self, node: Node, name: str) -> str | None:
        """Return the text of a field, or None when it is absent or null. Empty is invalid."""
        value = node.get(name)
        if value is None:
            return None
        if not isinstance(value, str) or value == "":
            self.fail(name)
        return value

    def text(self, node: Node, name: str) -> str:
        """Return the text of a field that must be there."""
        value = self.optional(node, name)
        if value is None:
            self.fail(name)
        return value

    def optional_amount(self, node: Node, name: str) -> str | None:
        """Return an amount in reais as it comes, or None. Its form is checked (pixPayment.R5)."""
        value = self.optional(node, name)
        if value is not None and _AMOUNT.fullmatch(value) is None:
            self.fail(name)
        return value

    def amount(self, node: Node, name: str) -> str:
        """Return an amount in reais that must be there, as it comes."""
        value = self.text(node, name)
        if _AMOUNT.fullmatch(value) is None:
            self.fail(name)
        return value
