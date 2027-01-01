# Copyright 2023-2026 Pietro Bondioli
"""The first and last values the rules take, in arguments and in replies. No connection is made."""

import json
from collections.abc import Callable
from typing import Any, cast

import pytest

from brasil_interface_apis import http
from brasil_interface_apis._json import to_json
from brasil_interface_apis._registry import REGISTRY
from brasil_interface_apis.errors import ApiErrorKind
from brasil_interface_apis.http import MAX_SAFE_INTEGER, Client, Reply
from tests.test_every_function import FIRST, arguments, bodies_of, changed, failure

RANGES = [
    ("aneel.listTariffFlags", "page", 1, 1_000_000),
    ("aneel.searchDatasets", "page", 1, 1_000_000),
    ("bcbRates.listDailyRates", "page", 1, 10_000_000),
    ("bcbRates.listHomeLoanRates", "page", 1, 10_000_000),
    ("bndes.searchDatasets", "page", 1, 450_359_962_737_049),
    ("camara.getBill", "billId", 1, MAX_SAFE_INTEGER),
    ("camara.getDeputy", "deputyId", 1, MAX_SAFE_INTEGER),
    ("camara.listBills", "page", 1, MAX_SAFE_INTEGER),
    ("camara.listBills", "year", 1900, 2199),
    ("pncp.listTenders", "modality", 1, 9999),
    ("pncp.listTenders", "page", 1, MAX_SAFE_INTEGER),
    ("senado.getMatter", "code", 1, MAX_SAFE_INTEGER),
    ("senado.getSenator", "code", 1, MAX_SAFE_INTEGER),
    ("siconfi.getDca", "entityCode", 1, 9_999_999),
    ("siconfi.getDca", "year", 1, 9999),
    ("siconfi.getRreo", "period", 1, 6),
    ("tceSp.listRevenues", "month", 1, 12),
    ("tceSp.listRevenues", "year", 2014, 2100),
    ("tcu.listRulings", "limit", 1, 100),
    ("tcu.listRulings", "offset", 0, MAX_SAFE_INTEGER),
    ("transferegov.listActionPlans", "page", 1, 1_000_000),
    ("transferegov.listActionPlans", "year", 2020, 9999),
]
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


def call_with(fn: str, name: str, value: object) -> ApiErrorKind | None:
    """Call a function as in its first shared case, with one other argument. Return the error."""
    parent, key = next((p, k) for n, p, k in arguments(fn) if n == name)
    with changed(parent, key, value):
        error = failure(fn, FIRST[fn]["args"])
    return error and error.kind


def answer_of(fn: str) -> dict[str, Any]:
    """Return what a function gives for its first shared case, under the names of the spec."""
    answer = to_json(REGISTRY[fn].call(FIRST[fn]["args"], {}))
    return cast("dict[str, Any]", answer[0] if isinstance(answer, list) else answer)


@pytest.mark.parametrize(("fn", "name", "low", "high"), RANGES)
def test_a_number_is_taken_from_its_first_to_its_last_value(
    fn: str,
    name: str,
    low: int,
    high: int,
    reply: Callable[[object], list[str]],
) -> None:
    """Both ends are sent to the service; the numbers beside them are refused before that."""
    for value in (low, high):
        paths = reply(bodies_of(FIRST[fn])[0])
        assert call_with(fn, name, value) is None, value
        assert paths, value
    for value in (low - 1, high + 1):
        paths = reply(bodies_of(FIRST[fn])[0])
        assert call_with(fn, name, value) is ApiErrorKind.INVALID_ARGUMENT, value
        assert not paths, value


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
    ("left", "page"),
    [
        ({"paginasRestantes": 1}, {"items": [], "hasMore": True}),
        ({"paginasRestantes": 0}, {"items": [], "hasMore": False}),
        ({"numeroPagina": 1, "totalPaginas": 2}, {"items": [], "hasMore": True}),
        ({"numeroPagina": 2, "totalPaginas": 2}, {"items": [], "hasMore": False}),
        ({"numeroPagina": 0, "totalPaginas": MAX_SAFE_INTEGER}, {"items": [], "hasMore": True}),
    ],
)
def test_tenders_have_more_while_a_page_is_left(
    left: dict[str, int],
    page: dict[str, Any],
    reply: Callable[[object], list[str]],
) -> None:
    """One page left is enough; the last page has none after it (pncp.R4)."""
    reply({"data": [], **left})
    assert answer_of("pncp.listTenders") == page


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
    call_with(fn, name, "abc/de-._~")
    assert "abc%2Fde-._~" in paths[0]


@pytest.mark.parametrize("number", [1, MAX_SAFE_INTEGER])
def test_ids_of_a_reply_go_from_1_to_the_last_exact_integer(
    number: int,
    reply: Callable[[object], list[str]],
) -> None:
    """The first and the last id are read (camara.R5 to R7)."""
    for fn in ("camara.getBill", "camara.getDeputy"):
        body: Any = bodies_of(FIRST[fn])[0]
        body["dados"]["id"] = number
        reply(body)
        assert answer_of(fn)["id"] == number


@pytest.mark.parametrize("number", [-(2**31), 2**31 - 1])
def test_a_theme_code_is_any_32_bit_integer(
    number: int,
    reply: Callable[[object], list[str]],
) -> None:
    """Both ends are read, and the number beside them is not (ipeadata.R3)."""
    body: Any = bodies_of(FIRST["ipeadata.getMetadata"])[0]
    body["value"][0]["TEMCODIGO"] = number
    reply(body)
    assert answer_of("ipeadata.getMetadata")["themeCode"] == number
    body["value"][0]["TEMCODIGO"] = number + (1 if number > 0 else -1)
    reply(body)
    assert failure("ipeadata.getMetadata", ["X"]) is not None


@pytest.mark.parametrize(
    ("fn", "path", "field"),
    [
        ("camara.getDeputy", ("dados", "urlWebsite"), "website"),
        ("ipeadata.getMetadata", ("value", 0, "MULNOME"), "multiplier"),
        ("pncp.getOrgan", ("situacaoCadastral",), "status"),
        ("tcu.listRulings", (0, "sumario"), "summary"),
    ],
)
def test_a_text_that_was_null_in_every_recorded_reply_is_read(
    fn: str,
    path: tuple[str | int, ...],
    field: str,
    reply: Callable[[object], list[str]],
) -> None:
    """Each optional text of a reply goes to the field the rules give it."""
    body: Any = bodies_of(FIRST[fn])[0]
    parent = body
    for key in path[:-1]:
        parent = parent[key]
    assert parent[path[-1]] is None
    parent[path[-1]] = "given"
    reply(body)
    assert answer_of(fn)[field] == "given"


def test_a_bill_without_a_status_has_none(reply: Callable[[object], list[str]]) -> None:
    """`statusProposicao` may be null: then `status` and `statusBody` are none (camara.R7)."""
    body: Any = bodies_of(FIRST["camara.getBill"])[0]
    body["dados"]["statusProposicao"] = None
    reply(body)
    bill = answer_of("camara.getBill")
    assert (bill["status"], bill["statusBody"]) == (None, None)
