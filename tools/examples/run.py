"""Run every example of the docs in one language, so that a page never shows code that does not work.

Usage: python3 -E -s -m tools.examples.run UNIT (from the repo root, after the unit is built)

A core example must run, and give the result its comment shows when that is a text, a number or a boolean. A call of
`apis` must compile, or run up to the network, which this check refuses. A record or a list is not compared, and the
command line runs only its core commands. The examples of `crypto` are whole programs:
written.py says what each must print.
"""

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import cast

from tools.codegen import model
from tools.codegen.langs import _docs_snippets as snippets
from tools.codegen.langs import docs
from tools.examples import written
from tools.examples.programs import PROGRAMS, Example, Program

UNITS = {"go": "packages/go/brasilinterface"}
# The languages a unit checks: the CLI is built from the Rust package.
CHECKS = {"rust": ["rust", "cli"]}
# The languages that run a call of apis, with no network. The others only compile it.
CALLED = {"python", "ruby", "php"}
RESULT_MAX = 300


def examples(lang: str, package: str) -> list[Example]:
    """Return the examples the docs show for one language and package."""
    out: list[Example] = []
    for d in model.load():
        if d.package != package:
            continue
        cases = model.cases(d.id)
        for fn in d.functions:
            sample = snippets.pick_sample_case(fn, cases)
            code = next(s["code"] for s in docs.function_snippets(d, fn, cases) if s["lang"] == lang)
            code = code.removesuffix(snippets.result_comment(fn, sample, lang)).rstrip()
            head, _, call = code.rpartition("\n\n")
            out.append(Example(fn.id, head, call, None if sample is None else sample["expect"].get("returns")))
    return out


def run(program: Program, unit: Path) -> subprocess.CompletedProcess[str]:
    """Write a program, run it from the unit's folder and delete it."""
    with tempfile.TemporaryDirectory() as temporary:
        folder = Path(temporary) if program.place is None else unit / program.place
        made = not folder.exists()
        folder.mkdir(exist_ok=True)
        file = folder / program.name
        try:
            for name, content in ((program.name, program.source), *program.extra):
                (folder / name).write_bytes(content if isinstance(content, bytes) else content.encode())
            command = program.command.replace("{file}", str(file)).replace("{dir}", str(folder))
            return subprocess.run(["bash", "-c", command], cwd=unit, text=True, capture_output=True, check=False)
        finally:
            file.unlink()
            if made:
                shutil.rmtree(folder)


def plain(value: object) -> str | None:
    """Return a scalar as text with no quotes, escapes or line ends, or None for what is not compared."""
    if isinstance(value, (str, int)):
        return " ".join(str(value).replace("\\", "").replace('"', "").split())
    return None


def problem(lang: str, example: Example, got: str | None) -> str | None:
    """Return what is wrong with the result of an example, or None."""
    if got is None:
        return "it did not run"
    if got.startswith(("ERROR", "Err(")):
        return got[:RESULT_MAX]
    if lang == "cli":
        return (
            None
            if example.expect is None or json.loads(got)["returns"] == example.expect
            else f"it gives {got[:RESULT_MAX]}"
        )
    want = plain(example.expect)
    given = {plain(got), plain(unwrapped(got))}
    if want is None or want in given or (isinstance(example.expect, bool) and want.lower() in given):
        return None
    return f"it gives {got[:RESULT_MAX]}, and the docs show {want[:RESULT_MAX]}"


def unwrapped(got: str) -> str:
    """Return a Rust or Java result without its `Ok(...)`, `Some(...)` or `Optional[...]`."""
    for start, end in (("Ok(", ")"), ("Some(", ")"), ("Optional[", "]")):
        if got.startswith(start):
            got = got.removeprefix(start).removesuffix(end)
    return got


def check(lang: str, package: str, unit: Path) -> list[str]:
    """Run the examples of one package and return a line for each that is wrong."""
    program = PROGRAMS[lang]
    given = examples(lang, package)
    done = run(program(given, unit, package), unit)
    if done.returncode != 0:
        return [f"{lang} {package}: the examples do not compile or run\n{done.stdout[-4000:]}{done.stderr[-4000:]}"]
    got = dict(cast("tuple[str, str]", line.split("\t", 1)) for line in done.stdout.splitlines() if "\t" in line)
    if package == "apis":
        # A call that worked would mean that it left this computer.
        found = [(e, got.get(e.fn, "it did not run")) for e in given if lang in CALLED and got.get(e.fn) != "network"]
    else:
        found = [(e, problem(lang, e, got.get(e.fn))) for e in given]
    return [f"{lang} {e.fn}: {why}\n{e.call}" for e, why in found if why is not None]


def check_written(lang: str, unit: Path) -> list[str]:
    """Run the example programs of `crypto` and return a line for each that is wrong."""
    out: list[str] = []
    for domain, program, line in written.programs(lang, unit):
        done = run(program, unit)
        if done.returncode != 0 or done.stdout.strip() != line:
            got = f"{done.stdout[-4000:]}{done.stderr[-4000:]}"
            out.append(f"{lang} {domain}: its example must print {line!r}, and it gives\n{got}")
    return out


def main(argv: list[str]) -> int:
    """Check the examples of one unit."""
    unit = argv[0]
    folder = model.ROOT / UNITS.get(unit, f"packages/{unit}")
    problems = [
        line
        for lang in CHECKS.get(unit, [unit])
        for package in ("core", "apis")
        for line in check(lang, package, folder)
    ]
    problems += check_written(unit, folder)
    sys.stdout.write("\n".join(problems) or f"ok: the examples of the docs work in {unit}")
    sys.stdout.write("\n")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
