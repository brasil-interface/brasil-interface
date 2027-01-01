# Copyright 2023-2026 Pietro Bondioli
"""Every network case through respond(), judged as tools/conformance/run.py judges it.

The cases run against tools/replay/server.py, a local script. No live service is reached.
Retry waits are real. Each test runs its own case, so mutation testing credits each case to the
code it runs (a shared fixture would credit every case to the first test only).
"""

import http.client
import importlib
import json
import sys
from collections.abc import Iterator
from pathlib import Path
from typing import Any, cast

import pytest

from brasil_interface_apis._eval import respond

SPEC_STEMS: tuple[str, ...] = (
    "aneel",
    "bcbFocus",
    "bcbPtax",
    "bcbRates",
    "bcbSgs",
    "bndes",
    "brasilApi",
    "camara",
    "cep.apis",
    "ibge",
    "ibgeSidra",
    "ipeadata",
    "pncp",
    "senado",
    "siconfi",
    "tceSp",
    "tcu",
    "transferegov",
)  # cep.apis: the split apis half (DEC-3)
REPLAY_STEMS: tuple[str, ...] = (
    "aneel",
    "bcbFocus",
    "bcbPtax",
    "bcbRates",
    "bcbSgs",
    "bndes",
    "brasilApi",
    "camara",
    "cep",
    "ibge",
    "ibgeSidra",
    "ipeadata",
    "pncp",
    "senado",
    "siconfi",
    "tceSp",
    "tcu",
    "transferegov",
)


def repo_root() -> Path:
    """Return the nearest ancestor of this file that has spec/cases."""
    for parent in Path(__file__).resolve().parents:
        if (parent / "spec" / "cases").is_dir():
            return parent
    msg = "spec/cases not found above the test file"
    raise FileNotFoundError(msg)


ROOT = repo_root()
sys.path.append(str(ROOT))
RUN: Any = importlib.import_module("tools.conformance.run")  # stdlib only, the shared runner
SERVER: Any = importlib.import_module("tools.replay.server")
CASES: list[dict[str, Any]] = [
    case
    for path in [
        *(ROOT / "spec" / "cases" / f"{d}.json" for d in SPEC_STEMS),
        *(ROOT / "tools" / "replay" / "cases" / f"{d}.json" for d in REPLAY_STEMS),
    ]
    for case in json.loads(path.read_text())["cases"]
]


@pytest.fixture(scope="module")
def replay() -> Iterator[str]:
    """Serve the replays on a free local port until the module's tests end."""
    server = SERVER.start()
    yield server.url
    server.shutdown()
    server.server_close()


def check(base: str, key: str) -> str:
    """Return what the replay server says it missed for one case."""
    connection = http.client.HTTPConnection(base.removeprefix("http://"))
    try:
        connection.request("GET", f"/_check/{key}")
        return connection.getresponse().read().decode()
    finally:
        connection.close()


def run(case: dict[str, Any], base: str) -> tuple[dict[str, object], str]:
    """Run one case against the replay server, and read what the server says it missed."""
    key = f"{case['id']}/{case['fn'].split('.')[0]}/{case['fixture']}"
    given = case.get("options", {})
    if case["fixture"] == "sem-requisicao" and "baseUrl" in given:
        options = given  # its own URL is the point: no request may reach the replay server
    else:
        own = str(given.get("baseUrl"))
        options = {**given, "baseUrl": f"{base}/{key}{'/' if own.endswith('/') else ''}"}
    line = json.dumps({"fn": case["fn"], "args": case["args"], "options": options})
    return respond(line.encode()), check(base, key)


def test_finds_the_cases() -> None:
    """An empty case list would pass every case vacuously."""
    assert CASES


@pytest.mark.parametrize("index", range(len(CASES)), ids=[c["id"] for c in CASES])
def test_case(index: int, replay: str) -> None:
    """One case: the reply, the tolerance on retryAfter, and no recorded request left unmet."""
    expect = CASES[index]["expect"]
    got, unmet = run(CASES[index], replay)
    if "error" not in expect:
        assert got == {"returns": expect["returns"]}
    else:
        error = got.get("error")
        assert RUN.same_error(expect["error"], error, CASES[index]["fn"]), got
        assert RUN.misshapen(error, RUN.field_names(CASES[index])) is None, got
    assert unmet == ""


def test_a_sem_requisicao_case_keeps_its_own_base_url(replay: str) -> None:
    """A sem-requisicao case keeps its own baseUrl, so it reaches no replay server."""
    case: dict[str, Any] = {
        "id": "own-url",
        "fn": "ibge.listStates",
        "fixture": "sem-requisicao",
        "args": [],
        "options": {"baseUrl": "https:host"},
    }
    got, unmet = run(case, replay)
    error = cast("dict[str, Any]", got["error"])
    assert (error["kind"], error["field"]) == ("invalid_argument", "baseUrl"), got
    assert unmet == ""
