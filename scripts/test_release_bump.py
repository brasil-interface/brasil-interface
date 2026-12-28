"""Tests of the version bump: every place moves together, and nothing is written when the request is refused."""

import json
import re
import shutil
from pathlib import Path

import pytest
from release_bump import ALL, CLI_PAGES, PLAN, BumpError, bump
from release_guard import CHANGELOG, GO_VERSIONS, MANIFEST_VERSIONS, check_versions, read_versions

ROOT = Path(__file__).resolve().parent.parent
PLACES = {**MANIFEST_VERSIONS, **GO_VERSIONS}
PATHS = sorted({path for places in PLACES.values() for path, _ in places} | set(CLI_PAGES))
OLD = read_versions("ts", ROOT)[0][1]
NEW = "90.1.0"


@pytest.fixture
def tree(tmp_path: Path) -> Path:
    for path in PATHS:
        (tmp_path / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / path, tmp_path / path)
    (tmp_path / "release").mkdir()
    return tmp_path


def contents(root: Path) -> dict[str, str]:
    return {path: (root / path).read_text(encoding="utf-8") for path in PATHS}


def test_a_full_bump_moves_every_place_and_writes_the_plan(tree: Path) -> None:
    bump(NEW, "Refresh a table.", list(ALL), tree)
    for pkg_id in ALL:
        check_versions(pkg_id, NEW, tree)
    assert json.loads((tree / PLAN).read_text(encoding="utf-8")) == {"version": NEW, "packages": list(ALL)}
    for page in CLI_PAGES:
        text = (tree / page).read_text(encoding="utf-8")
        assert f"brasili_{NEW}-1_amd64.deb" in text
        assert OLD not in text


def test_a_changelog_keeps_its_old_entries_under_the_new_one(tree: Path) -> None:
    path = next(path for path, pattern in PLACES["dart"] if pattern == CHANGELOG)
    before = (tree / path).read_text(encoding="utf-8")
    bump(NEW, "Refresh a table.", list(ALL), tree)
    assert (tree / path).read_text(encoding="utf-8") == f"## {NEW}\n\n- Refresh a table.\n\n{before}"


def test_no_user_agent_of_ours_is_missing_from_the_table() -> None:
    """A new test or constant that repeats the version must be in the table, or the next bump leaves it behind."""
    own = re.compile(rf"brasil-interface/{re.escape(OLD)}|VERSION[^\n]{{0,12}}[\"']{re.escape(OLD)}[\"']")
    skip = {"node_modules", "target", "_build", "deps", ".dart_tool", "vendor", "dist", ".venv", "bin", "obj"}
    kinds = {".ts", ".py", ".rs", ".go", ".rb", ".ex", ".exs", ".php", ".java", ".cs", ".dart", ".md"}
    found = {
        path.relative_to(ROOT).as_posix()
        for path in (ROOT / "packages").rglob("*")
        if path.suffix in kinds and not skip & set(path.parts) and own.search(path.read_text(encoding="utf-8"))
    }
    assert found <= set(PATHS)


def test_only_the_named_packages_move(tree: Path) -> None:
    before = contents(tree)
    bump(NEW, "Fix a gem.", ["ruby", "ruby-apis"], tree)
    changed = {path for path, text in contents(tree).items() if text != before[path]}
    assert changed == {path for pkg_id in ("ruby", "ruby-apis") for path, _ in PLACES[pkg_id]}
    assert json.loads((tree / PLAN).read_text(encoding="utf-8"))["packages"] == ["ruby", "ruby-apis"]


@pytest.mark.parametrize(
    ("version", "notes", "ids", "reason"),
    [
        (OLD, "Same.", ALL, "already at"),
        ("0.9.9", "Older.", ALL, "already at"),
        ("90.1", "Short.", ALL, "not X.Y.Z"),
        (NEW, " ", ALL, "notes"),
        (NEW, "Fine\n## 91.0.0", ALL, "notes"),
        (NEW, "Unknown.", ("cobol",), "unknown"),
        (NEW, "Half.", ("rust-cli",), "share one version"),
        (NEW, "Half.", ("java",), "share one version"),
    ],
)
def test_a_refused_bump_writes_nothing(tree: Path, version: str, notes: str, ids: tuple[str, ...], reason: str) -> None:
    before = contents(tree)
    with pytest.raises(BumpError, match=reason):
        bump(version, notes, list(ids), tree)
    assert contents(tree) == before
    assert not (tree / PLAN).exists()
