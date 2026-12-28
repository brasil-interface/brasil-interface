"""Set a new version everywhere it is written and write the release plan, release/plan.json.

Usage: release_bump.py <X.Y.Z> --notes TEXT [--only ID ...] [--root DIR]

The places are the ones release_guard.py checks, plus the CLI install pages of the docs, which name the .deb and .rpm
files. SPEC_VERSION is not a package version and stays as it is. Without --only every package moves to the new version.
`make release-pr` runs this on a fresh branch and opens the pull request; merging that starts release-train.yml.
"""

import argparse
import json
import re
import sys
from pathlib import Path

from release_guard import (
    CHANGELOG,
    GO_MODULES,
    GO_VERSIONS,
    MANIFEST_VERSIONS,
    PACKAGES,
    SEMVER,
    SHARED_VERSION,
    ReleaseError,
    check_versions,
    read_versions,
)

PLAN = "release/plan.json"
ALL = (*PACKAGES, *GO_MODULES)
CLI_PAGES = tuple(f"docs/src/content/docs/{lang}cli/index.mdx" for lang in ("", "en/", "es/"))


class BumpError(ReleaseError):
    """The bump is refused; nothing was written."""


def as_numbers(version: str) -> tuple[int, ...]:
    """Return X.Y.Z as numbers, so versions compare by value."""
    return tuple(int(part) for part in version.split("."))


def check_request(version: str, notes: str, ids: list[str], root: Path) -> None:
    """Refuse a version that is not newer, an unknown id, or half of a group that shares its version."""
    if re.fullmatch(SEMVER, version) is None:
        msg = f"{version!r} is not X.Y.Z"
        raise BumpError(msg)
    if not notes.strip() or re.search(r"^#", notes, re.MULTILINE):
        msg = "the notes must say something, without headings"
        raise BumpError(msg)
    if unknown := sorted(set(ids) - set(ALL)):
        msg = f"unknown package ids {unknown}; known: {list(ALL)}"
        raise BumpError(msg)
    for group in SHARED_VERSION:
        if missing := [pkg_id for pkg_id in group if pkg_id not in ids and set(group) & set(ids)]:
            msg = f"{list(group)} share one version; add {missing}"
            raise BumpError(msg)
    for pkg_id in ids:
        for path, current in read_versions(pkg_id, root):
            if as_numbers(version) <= as_numbers(current):
                msg = f"{path} is already at {current}, not below {version}"
                raise BumpError(msg)


def set_version(path: Path, pattern: str, version: str, notes: str) -> None:
    """Rewrite the one version the pattern names, or add an entry on top of a changelog."""
    text = path.read_text(encoding="utf-8")
    if pattern == CHANGELOG:
        path.write_text(f"## {version}\n\n- {notes.strip()}\n\n{text}", encoding="utf-8")
        return
    match = re.search(pattern, text, re.MULTILINE)
    if match is not None and match[1] != version:
        path.write_text(text[: match.start(1)] + version + text[match.end(1) :], encoding="utf-8")


def bump(version: str, notes: str, ids: list[str], root: Path) -> None:
    """Write the version for the given ids, then the plan, and check the result the way the release does."""
    check_request(version, notes, ids, root)
    ids = [pkg_id for pkg_id in ALL if pkg_id in ids]
    if "rust-cli" in ids:
        old = re.escape(read_versions("rust-cli", root)[0][1])
        for page in CLI_PAGES:
            text = (root / page).read_text(encoding="utf-8")
            (root / page).write_text(re.sub(rf"(?<![0-9.]){old}(?![0-9.])", version, text), encoding="utf-8")
    for pkg_id in ids:
        for path, pattern in MANIFEST_VERSIONS.get(pkg_id) or GO_VERSIONS.get(pkg_id, ()):
            set_version(root / path, pattern, version, notes)
        check_versions(pkg_id, version, root)
    plan = {"version": version, "packages": ids}
    (root / PLAN).write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8")


def main(argv: list[str]) -> int:
    """Run the bump from the command line and return its exit status."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("version")
    parser.add_argument("--notes", required=True)
    parser.add_argument("--only", nargs="*", default=[])
    parser.add_argument("--root", type=Path, default=Path())
    args = parser.parse_args(argv)
    try:
        bump(args.version, args.notes, args.only or list(ALL), args.root)
    except ReleaseError as error:
        sys.stderr.write(f"bump refused: {error}\n")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
