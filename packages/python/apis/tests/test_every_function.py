# Copyright 2023-2026 Pietro Bondioli
"""What the conventions ask of every network function, with a recorded reply of its shared cases.

No connection is made: each request gets the next recorded reply.
"""

import contextlib
import copy
import json
from collections.abc import Callable, Generator, Iterator, Sequence
from http import HTTPStatus
from typing import Any, cast

import pytest

from brasil_interface_apis import _post, http
from brasil_interface_apis._registry import REGISTRY
from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.http import Client, Reply
from tests.test_conformance import CASES, ROOT, RUN, SERVER

type Box = dict[str, Any] | list[Any]  # a JSON object or array

LEFT_OUT = object()
WRONG_TYPES: tuple[object, ...] = ({}, [], 0.5, LEFT_OUT)
NOT_RECORDS: tuple[object, ...] = (1, "x", [])
BAD_VALUES: tuple[object, ...] = (None, True, 1.5, -1, 10**17, "", "\ud800", "x" * 5000, {})


def recorded(case: dict[str, Any]) -> list[dict[str, Any]]:
    """Return the recorded exchanges of a case."""
    exchanges: list[dict[str, Any]] = SERVER.load(case["fn"].split(".")[0], case["fixture"])
    return exchanges


def is_json(case: dict[str, Any]) -> bool:
    """Return whether every reply of a case is a 200 with a JSON body."""
    for exchange in recorded(case):
        response = exchange["response"]
        if response.get("status", HTTPStatus.OK) != HTTPStatus.OK or "body" not in response:
            return False
        try:
            body_of(response)
        except ValueError:
            return False
    return True


def body_of(response: dict[str, Any]) -> Box:
    """Return the JSON value of a recorded reply, which may be recorded as text."""
    body = response["body"]
    return cast("Box", json.loads(body) if isinstance(body, str) else body)


REFUSED = (ApiErrorKind.INVALID_ARGUMENT, ApiErrorKind.INVALID_INPUT)

# The first case of each function that returns something.
FIRST: dict[str, dict[str, Any]] = {}
for _case in CASES:
    if _case["expect"].get("returns") and _case["fn"] not in FIRST and is_json(_case):
        FIRST[_case["fn"]] = _case
PARAMS = pytest.mark.parametrize("fn", sorted(FIRST))


def bodies_of(case: dict[str, Any]) -> list[Box]:
    """Return the JSON values of the replies of a case."""
    return [body_of(e["response"]) for e in recorded(case)]


@pytest.fixture
def answer(monkeypatch: pytest.MonkeyPatch) -> Callable[[Sequence[Any]], list[Client]]:
    """Return a factory: given JSON replies (the last repeats), it gives the clients that ask."""

    def start(bodies: Sequence[Any]) -> list[Client]:
        clients: list[Client] = []

        def send(client: Client, _path: str, *_: object) -> Reply:
            clients.append(client)
            return Reply(200, json.dumps(bodies[min(len(clients), len(bodies)) - 1]))

        monkeypatch.setattr(http, "send_request", send)
        monkeypatch.setattr(_post, "send_request", send)
        return clients

    return start


def failure(fn: str, args: list[Any]) -> BrasilInterfaceApiError | None:
    """Call a function. Return its error, or None when it answers."""
    try:
        REGISTRY[fn].call(args, {})
    except BrasilInterfaceApiError as error:
        return error
    return None


def shape(error: BrasilInterfaceApiError) -> dict[str, object]:
    """Return the fields the shared runner checks."""
    return {"message": error.message, "rule": error.rule, "field": error.field}


@contextlib.contextmanager
def changed(box: Box, key: str | int, value: object) -> Generator[None]:
    """Put another value at one place of an object or array, or take the key out, for a while."""
    parent: Any = box
    before: Any = copy.copy(parent)
    if value is not LEFT_OUT:
        parent[key] = value
    elif isinstance(key, str):
        del parent[key]
    yield
    parent.clear()
    (parent.update if isinstance(before, dict) else parent.extend)(before)


def places(box: Box) -> Iterator[tuple[Any, Any]]:
    """Yield each (parent, key) inside a JSON value; of a list, only the first and last items."""
    keys = list(box) if isinstance(box, dict) else sorted({0, len(box) - 1}) if box else []
    for key in keys:
        parent: Any = box
        yield parent, key
        if isinstance(parent[key], dict | list):
            yield from places(parent[key])


@PARAMS
def test_a_reply_of_the_wrong_shape_is_upstream_and_names_the_function(
    fn: str,
    answer: Callable[[Sequence[Any]], list[Client]],
) -> None:
    """A part of a reply that has another type or is left out is ignored or `upstream` (C-ERR-2)."""
    bodies = bodies_of(FIRST[fn])
    refused = 0
    for parent, key in list(places(bodies)):
        for wrong in WRONG_TYPES:
            with changed(parent, key, wrong):
                answer(copy.deepcopy(bodies))
            error = failure(fn, FIRST[fn]["args"])
            if error is not None:
                refused += 1
                assert (error.kind, error.function) == (ApiErrorKind.UPSTREAM, fn), key
                assert RUN.misshapen(shape(error), set()) is None, key
    assert refused


def arguments(fn: str) -> Iterator[tuple[str, Any, Any]]:
    """Yield the name, the parent and the key of each argument, and of each field of a record."""
    domain, op = fn.split(".")
    path = ROOT / "spec" / "domains" / domain / "contract.json"
    contract = json.loads(path.read_text())
    args = FIRST[fn]["args"]
    for index, param in enumerate(contract["functions"][op]["params"]):
        if index < len(args) and isinstance(args[index], dict):
            for name in contract["types"][param["type"].removeprefix("record<").rstrip(">?")]:
                yield name, args[index], name
        elif index < len(args):
            yield param["name"], args, index


@pytest.mark.parametrize("fn", sorted(fn for fn in FIRST if FIRST[fn]["args"]))
def test_a_bad_value_names_the_function_the_field_and_a_rule(
    fn: str,
    answer: Callable[[Sequence[Any]], list[Client]],
) -> None:
    """A refused argument is an error with the five fields, before any request (C-ERR-3)."""
    for name, parent, key in arguments(fn):
        for bad in BAD_VALUES:
            clients = answer(bodies_of(FIRST[fn]))
            with changed(parent, key, bad):
                error = failure(fn, FIRST[fn]["args"])
            if error is not None and error.kind is not ApiErrorKind.UPSTREAM:
                assert error.kind in REFUSED, (name, bad)
                assert error.function == fn, (name, bad)
                # Only an invalid_argument must name its field (C-ERR-3).
                assert error.field in {name, None}, (name, bad)
                checked = {"kind": error.kind, **shape(error)}
                assert RUN.misshapen(checked, {name}) is None, (name, bad)
                assert not clients, (name, bad)


@PARAMS
def test_the_options_reach_the_request(
    fn: str,
    answer: Callable[[Sequence[Any]], list[Client]],
) -> None:
    """Without options a call has 10 seconds and an https service; given ones are sent (C-NET-2)."""
    clients = answer(bodies_of(FIRST[fn]))
    REGISTRY[fn].call(FIRST[fn]["args"], {})
    given = {"base_url": "http://example.test", "timeout": 3, "user_agent": "probe/1"}
    asked = answer(bodies_of(FIRST[fn]))
    REGISTRY[fn].call(FIRST[fn]["args"], given)
    assert clients
    assert asked
    for client in clients:
        assert (client.fn, client.timeout) == (fn, 10)
        assert client.base_url.startswith("https://")
    for client in asked:
        assert client == Client(fn, "http://example.test", 3, "probe/1")


QUERIES = sorted(
    fn for fn, case in FIRST.items() if case["args"] and isinstance(case["args"][0], dict)
)


@pytest.mark.parametrize("fn", QUERIES)
def test_a_query_that_is_not_a_record_is_refused(fn: str) -> None:
    """The record itself is an argument: another type is an invalid_argument that names it."""
    domain, op = fn.split(".")
    contract = json.loads((ROOT / "spec" / "domains" / domain / "contract.json").read_text())
    name = contract["functions"][op]["params"][0]["name"]
    for bad in NOT_RECORDS:
        error = failure(fn, [bad])
        assert error is not None, bad
        got = (error.kind, error.function, error.field)
        assert got == (ApiErrorKind.INVALID_ARGUMENT, fn, name), bad
