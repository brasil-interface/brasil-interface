# Copyright 2023-2026 Pietro Bondioli
"""Full pages and text in a path: what the shared cases cannot hold. No connection is made."""

import json
from collections.abc import Callable
from typing import Any, cast

import pytest

from brasil_interface_apis import http
from brasil_interface_apis._json import to_json
from brasil_interface_apis._registry import REGISTRY
from brasil_interface_apis.http import Client, Reply
from tests.test_every_function import FIRST, arguments, bodies_of, changed, failure

PAGE = 100


@pytest.fixture
def reply(monkeypatch: pytest.MonkeyPatch) -> Callable[[object], list[str]]:
    """Return a factory: given a JSON reply, it gives the paths that are asked."""

    def start(body: object) -> list[str]:
        paths: list[str] = []

        def send(_client: Client, path: str) -> Reply:
            paths.append(path)
            return Reply(200, json.dumps(body))

        monkeypatch.setattr(http, "send_request", send)
        return paths

    return start


def answer_of(fn: str) -> dict[str, Any]:
    """Return what a function gives for its first shared case, under the names of the spec."""
    answer = to_json(REGISTRY[fn].call(FIRST[fn]["args"], {}))
    return cast("dict[str, Any]", answer[0] if isinstance(answer, list) else answer)


@pytest.mark.parametrize(
    ("fn", "rows_at"),
    [
        ("bcbRates.listDailyRates", "value"),
        ("bcbRates.listHomeLoanRates", "value"),
        ("transferegov.listActionPlans", None),
    ],
)
def test_a_full_page_has_more_only_when_another_row_came(
    fn: str,
    rows_at: str | None,
    reply: Callable[[object], list[str]],
) -> None:
    """100 rows are all there is; of 101, the first 100 are given (bcbRates.R5, transferegov.R4)."""
    body: Any = bodies_of(FIRST[fn])[0]
    row = (body[rows_at] if rows_at else body)[0]
    for count in (PAGE, PAGE + 1):
        rows = [row] * count
        reply({rows_at: rows} if rows_at else rows)
        page = answer_of(fn)
        assert (len(page["items"]), page["hasMore"]) == (PAGE, count > PAGE)


@pytest.mark.parametrize(
    ("fn", "name"),
    [
        ("aneel.searchDatasets", "query"),
        ("bcbFocus.getExpectations", "indicator"),
        ("bcbRates.listDailyRates", "modality"),
        ("bcbRates.listDailyRates", "segment"),
        ("bcbRates.listHomeLoanRates", "modality"),
        ("bndes.getDataset", "name"),
        ("bndes.searchDatasets", "query"),
        ("cep.getInfoByAddress", "city"),
        ("cep.getInfoByAddress", "street"),
        ("ipeadata.getMetadata", "seriesCode"),
        ("siconfi.getDca", "annex"),
    ],
)
def test_a_slash_in_a_text_never_cuts_the_path(
    fn: str,
    name: str,
    reply: Callable[[object], list[str]],
) -> None:
    """Only letters, digits and `-._~` go as they are (RFC 3986)."""
    paths = reply(bodies_of(FIRST[fn])[0])
    parent, key = next((p, k) for n, p, k in arguments(fn) if n == name)
    with changed(parent, key, "abc/de-._~"):
        failure(fn, FIRST[fn]["args"])
    assert "abc%2Fde-._~" in paths[0]
