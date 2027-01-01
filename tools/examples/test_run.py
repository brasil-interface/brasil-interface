"""Tests for the check that runs the examples of the docs."""

import runpy
import sys
from pathlib import Path

import pytest

from tools.examples import run
from tools.examples.programs import PROGRAMS, Example, Program


def example(call: str = "f(1)", expect: object = "a", fn: str = "demo.f") -> Example:
    """Return an example of one call."""
    return Example(fn, "import demo", call, expect)


def test_an_example_splits_the_variables_of_go_from_its_call() -> None:
    e = example('page := int64(2)\nkind := "a"\ndemo.F(&page,\n\tkind)')
    assert e.before == 'page := int64(2)\nkind := "a"\n'
    assert e.expr == "demo.F(&page,\n\tkind)"
    assert example("f(1);").expr == "f(1)"


@pytest.mark.parametrize("lang", sorted(PROGRAMS))
@pytest.mark.parametrize("package", ["core", "apis"])
def test_every_program_has_the_call_of_every_example(lang: str, package: str) -> None:
    program = PROGRAMS[lang]([example("f(1)"), example("f(2)", fn="demo.g")], Path("/unit"), package)
    if (lang, package) == ("cli", "apis"):
        assert "f(1)" not in program.source  # a command that calls an API would reach it
        return
    assert "f(1)" in program.source
    assert "f(2)" in program.source
    assert "demo.g" in program.source


def test_examples_are_the_ones_of_the_docs() -> None:
    found = {e.fn: e for e in run.examples("python", "core")}
    e = found["cpf.isValid"]
    assert (e.imports, e.call, e.expect) == (
        "from brasil_interface import cpf",
        'cpf.is_valid("172.868.097-25")',
        True,
    )
    assert "bcbPtax.getRate" in {e.fn for e in run.examples("python", "apis")}


@pytest.mark.parametrize("lang", sorted(set(PROGRAMS) - {"cli"}))
def test_the_written_examples_are_in_every_language(lang: str) -> None:
    found = {e.fn: e for e in run.examples(lang, "apis")}
    for fn in ("govbr.authorizationUrl", "govbr.exchangeCode"):
        assert found[fn].imports
        assert "the-id-gov.br-gave-you" in found[fn].expr
    for fn in ("receivedInvoice.listSince", "receivedInvoice.getByNsu", "receivedInvoice.getByKey"):
        assert "the text of cert.pem" in found[fn].expr


@pytest.mark.parametrize(
    ("lang", "expect", "got"),
    [
        ("python", "a", "a"),
        ("python", True, "True"),
        ("rust", "a", 'Ok(Some("a"))'),
        ("java", "a", "Optional[a]"),
        ("rust", True, "Ok(true)"),
        ("rust", '{"a":"b"}', r'Ok("{\"a\":\"b\"}")'),
        # A record or a list is only run, not compared.
        ("python", {"a": 1}, "Info(a=1)"),
        ("cli", {"a": 1}, '{"returns": {"a": 1}}'),
        ("cli", None, '{"returns": "random"}'),
    ],
)
def test_a_right_result_is_no_problem(lang: str, expect: object, got: str) -> None:
    assert run.problem(lang, example(expect=expect), got) is None


@pytest.mark.parametrize(
    ("lang", "expect", "got"),
    [
        ("python", "a", None),
        ("python", "a", "ERROR no such name"),
        ("rust", "a", 'Err("bad")'),
        ("python", "a", "b"),
        ("python", True, "False"),
        ("python", "A09", "a09"),
        ("cli", {"a": 1}, '{"returns": {"a": 2}}'),
    ],
)
def test_a_wrong_result_is_a_problem(lang: str, expect: object, got: str | None) -> None:
    assert run.problem(lang, example(expect=expect), got)


def shell(source: str, place: str | None = None) -> Program:
    """Return a program for the shell. It has a second file when it goes to a temporary folder."""
    extra = (("more", ""),) if place is None else ()
    command = "bash {file} && test -f {dir}/more" if extra else "bash {file}"
    return Program("examples.sh", source, command, place, extra)


def test_run_deletes_what_it_wrote(tmp_path: Path) -> None:
    kept = tmp_path / "kept"
    kept.mkdir()
    (kept / "own").touch()
    for place in (None, "new", "kept"):
        assert run.run(shell("echo hi", place), tmp_path).stdout == "hi\n"
    assert [p.relative_to(tmp_path).as_posix() for p in sorted(tmp_path.rglob("*"))] == ["kept", "kept/own"]


def test_check_reports_each_wrong_example(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    given = [example(), example(fn="demo.g")]

    def examples(_lang: str, _package: str) -> list[Example]:
        return given

    def program(_examples: list[Example], _unit: Path, _package: str) -> Program:
        return shell(outcome["source"])

    monkeypatch.setattr(run, "examples", examples)
    outcome = {"source": "printf 'demo.f\\ta\\ndemo.g\\tb\\nother line\\n'"}
    monkeypatch.setitem(PROGRAMS, "sh", program)
    assert run.check("sh", "core", tmp_path) == ["sh demo.g: it gives b, and the docs show a\nf(1)"]
    outcome["source"] = "echo no such name >&2; exit 1"
    assert "no such name" in run.check("sh", "core", tmp_path)[0]
    outcome["source"] = "true"
    assert run.check("sh", "apis", tmp_path) == []  # compiled only
    assert len(run.check("sh", "core", tmp_path)) == len(given)
    monkeypatch.setattr(run, "CALLED", {"sh"})
    outcome["source"] = "printf 'demo.f\\tnetwork\\ndemo.g\\ta real reply\\n'"
    assert run.check("sh", "apis", tmp_path) == ["sh demo.g: a real reply\nf(1)"]
    monkeypatch.setattr(run, "BUILT", {"demo.g": "a real"})
    assert run.check("sh", "apis", tmp_path) == []
    outcome["source"] = "true"
    assert len(run.check("sh", "apis", tmp_path)) == len(given)


def test_main_checks_the_cli_with_rust(monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]) -> None:
    seen: list[tuple[str, str]] = []

    def check(lang: str, package: str, _unit: Path) -> list[str]:
        seen.append((lang, package))
        return ["cli demo.f: wrong"] if lang == "cli" and package == "core" else []

    monkeypatch.setattr(run, "check", check)
    assert run.main(["go"]) == 0
    assert capsys.readouterr().out == "ok: the examples of the docs work in go\n"
    assert run.main(["rust"]) == 1
    assert capsys.readouterr().out == "cli demo.f: wrong\n"
    assert seen[2:] == [("rust", "core"), ("rust", "apis"), ("cli", "core"), ("cli", "apis")]


def test_a_unit_with_no_examples_fails(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(sys, "argv", ["run", "lean"])
    with pytest.raises(KeyError, match="lean"):
        runpy.run_path(str(run.__file__), run_name="__main__")
