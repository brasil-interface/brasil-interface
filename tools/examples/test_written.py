"""The example programs of `crypto`: every one has its files, and a wrong one is reported."""

from pathlib import Path

import pytest

from tools.examples import run, written
from tools.examples.programs import Program


def test_every_example_gets_its_files_and_says_what_it_prints(tmp_path: Path) -> None:
    seen = {(domain, path.stem) for domain in written.DOMAINS for path in (written.EXAMPLES / domain).iterdir()}
    given = {(d, lang) for lang in written.PROGRAMS for d, _, _ in written.programs(lang, tmp_path)}
    assert given == seen  # no file without a program
    for lang in written.PROGRAMS:
        for _, program, line in written.programs(lang, tmp_path):
            assert all(name in program.source for name in ("certificate.pem", "a1.pfx") if name in dict(program.extra))
            assert line


def test_check_written_reports_a_program_that_fails_or_prints_another_line(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    def shell(source: str, _unit: Path) -> Program:
        return Program("example.sh", source, "cd {dir} && bash {file}")

    monkeypatch.setattr(written, "EXAMPLES", tmp_path)
    monkeypatch.setattr(written, "DOMAINS", {"demo": (lambda: {"input": "as written\n"}, "as written")})
    monkeypatch.setitem(written.PROGRAMS, "sh", shell)
    assert run.check_written("sh", tmp_path) == []  # no example in this language
    (tmp_path / "demo").mkdir()
    example = tmp_path / "demo/sh.txt"
    example.write_text("cat input")
    assert run.check_written("sh", tmp_path) == []
    example.write_text("echo another")
    assert run.check_written("sh", tmp_path) == [
        "sh demo: its example must print 'as written', and it gives\nanother\n"
    ]
    example.write_text("cat input; exit 1")
    assert len(run.check_written("sh", tmp_path)) == 1
