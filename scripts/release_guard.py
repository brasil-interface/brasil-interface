"""Stop a release unless the package is allowed, its publish guard is gone and its versions match the tag.

Usage: release_guard.py <tag> [--root DIR]

A tag is <id>-v<X.Y.Z>, for example ts-v0.1.0: plain X.Y.Z, no leading zeros, no pre-release and no build part.
When the release may go ahead, the script prints id, registry, dir and version as key=value lines for $GITHUB_OUTPUT.
A release needs three things. The id is listed in release/allowed.json. The manifest guard named in PACKAGES is gone.
Every version that MANIFEST_VERSIONS names for the package is the tag's version: the manifest's own version, the pins
to sibling packages, the lockfiles, the default User-Agent and the newest changelog entry. Elixir and PHP have no
manifest guard, so for them the allowlist is the only gate.
"""

import argparse
import json
import re
import sys
from dataclasses import dataclass
from pathlib import Path

ALLOWED = "release/allowed.json"
SEMVER = r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)"
TAG = re.compile(rf"(?P<id>[a-z0-9-]+)-v(?P<version>{SEMVER})")


@dataclass(frozen=True)
class Package:
    """Where a package lives, which registry it goes to, and the manifest line that blocks it."""

    registry: str
    dir: str
    guard_file: str | None = None
    guard_text: str = ""


PACKAGES: dict[str, Package] = {
    "ts": Package("npm", "packages/ts", "packages/ts/package.json", '"private": true'),
    "ts-apis": Package("npm", "packages/ts/apis", "packages/ts/apis/package.json", '"private": true'),
    "python": Package("pypi", "packages/python", "packages/python/pyproject.toml", "Private :: Do Not Upload"),
    "python-apis": Package(
        "pypi", "packages/python/apis", "packages/python/apis/pyproject.toml", "Private :: Do Not Upload"
    ),
    "rust-core": Package("crates", "packages/rust/core", "packages/rust/core/Cargo.toml", "publish = false"),
    "rust-apis": Package("crates", "packages/rust/apis", "packages/rust/apis/Cargo.toml", "publish = false"),
    "rust-cli": Package("crates", "packages/rust/cli", "packages/rust/cli/Cargo.toml", "publish = false"),
    "csharp": Package(
        "nuget",
        "packages/csharp/src/BrasilInterface",
        "packages/csharp/src/BrasilInterface/BrasilInterface.csproj",
        "<IsPackable>false</IsPackable>",
    ),
    "csharp-apis": Package(
        "nuget",
        "packages/csharp/apis/src/BrasilInterface.Apis",
        "packages/csharp/apis/src/BrasilInterface.Apis/BrasilInterface.Apis.csproj",
        "<IsPackable>false</IsPackable>",
    ),
    # The release job uploads a bundle and never runs mvn deploy, so this line only blocks a deploy by hand.
    "java": Package(
        "maven", "packages/java", "packages/java/parent/pom.xml", "<maven.deploy.skip>true</maven.deploy.skip>"
    ),
    "java-apis": Package(
        "maven", "packages/java/apis", "packages/java/parent/pom.xml", "<maven.deploy.skip>true</maven.deploy.skip>"
    ),
    "ruby": Package(
        "rubygems",
        "packages/ruby",
        "packages/ruby/brasil_interface.gemspec",
        '"allowed_push_host" => "not published"',
    ),
    "ruby-apis": Package(
        "rubygems",
        "packages/ruby/apis",
        "packages/ruby/apis/brasil_interface-apis.gemspec",
        '"allowed_push_host" => "not published"',
    ),
    "dart": Package("pub", "packages/dart", "packages/dart/pubspec.yaml", "publish_to: none"),
    "dart-apis": Package("pub", "packages/dart/apis", "packages/dart/apis/pubspec.yaml", "publish_to: none"),
    "elixir": Package("hex", "packages/elixir"),
    "elixir-apis": Package("hex", "packages/elixir/apis"),
    "php": Package("packagist", "packages/php"),
    "php-apis": Package("packagist", "packages/php/apis"),
}

RUST_WORKSPACE = "packages/rust/Cargo.toml"
JAVA_PARENT = "packages/java/parent/pom.xml"
JAVA_PARENT_PIN = r"<artifactId>parent</artifactId>\s*<version>([^<]+)</version>"

# The three crates share the workspace version, so each one checks every place that repeats it.
RUST_VERSIONS = (
    (RUST_WORKSPACE, r'^version = "([^"]+)"'),
    ("packages/rust/cli/Cargo.toml", r'^brasil_interface = \{ path = "\.\./core", version = "([^"]+)" \}'),
    ("packages/rust/cli/Cargo.toml", r'^brasil_interface_apis = \{ path = "\.\./apis", version = "([^"]+)" \}'),
    ("packages/rust/Cargo.lock", r'^name = "brasil_interface"\nversion = "([^"]+)"'),
    ("packages/rust/Cargo.lock", r'^name = "brasil_interface_apis"\nversion = "([^"]+)"'),
    ("packages/rust/Cargo.lock", r'^name = "brasil_interface_conformance"\nversion = "([^"]+)"'),
    ("packages/rust/Cargo.lock", r'^name = "brasili"\nversion = "([^"]+)"'),
)
UA = r"brasil-interface/([0-9.]+[0-9])"
# The newest changelog entry. release_bump.py adds a new one on top; it rewrites every other place in this table.
CHANGELOG = r"\A## (\S+)$"

# Each entry is (file, pattern). The pattern has one group, the version, and must match exactly once in its file.
MANIFEST_VERSIONS: dict[str, tuple[tuple[str, str], ...]] = {
    "ts": (
        ("packages/ts/package.json", r'^  "version": "([^"]+)"'),
        ("packages/ts/package-lock.json", r'^  "version": "([^"]+)"'),
        (
            "packages/ts/package-lock.json",
            r'^      "name": "@brasil-interface/core",\n      "version": "([^"]+)"',
        ),
    ),
    "ts-apis": (
        ("packages/ts/apis/package.json", r'^  "version": "([^"]+)"'),
        ("packages/ts/apis/src/http.ts", r'^export const VERSION = "([^"]+)"'),
        ("packages/ts/apis/test/http.test.ts", UA),
    ),
    "python": (
        ("packages/python/pyproject.toml", r'^version = "([^"]+)"'),
        ("packages/python/uv.lock", r'^name = "brasil-interface"\nversion = "([^"]+)"'),
    ),
    "python-apis": (
        ("packages/python/apis/pyproject.toml", r'^version = "([^"]+)"'),
        ("packages/python/apis/uv.lock", r'^name = "brasil-interface-apis"\nversion = "([^"]+)"'),
        ("packages/python/apis/src/brasil_interface_apis/http.py", r'^VERSION: Final = "([^"]+)"'),
    ),
    "rust-core": RUST_VERSIONS,
    "rust-apis": RUST_VERSIONS,
    "rust-cli": RUST_VERSIONS,
    "csharp": (("packages/csharp/src/BrasilInterface/BrasilInterface.csproj", r"<Version>([^<]+)</Version>"),),
    "csharp-apis": (
        ("packages/csharp/apis/src/BrasilInterface.Apis/BrasilInterface.Apis.csproj", r"<Version>([^<]+)</Version>"),
        ("packages/csharp/apis/src/BrasilInterface.Apis/Http.cs", r'const string Version = "([^"]+)"'),
        ("packages/csharp/apis/tests/BrasilInterface.Apis.Tests/ClientTests.cs", UA),
    ),
    "java": ((JAVA_PARENT, r"^  <version>([^<]+)</version>"), ("packages/java/pom.xml", JAVA_PARENT_PIN)),
    "java-apis": (
        (JAVA_PARENT, r"^  <version>([^<]+)</version>"),
        ("packages/java/apis/pom.xml", JAVA_PARENT_PIN),
        ("packages/java/apis/src/main/java/br/com/brasilinterface/apis/Http.java", r'String VERSION = "([^"]+)"'),
        ("packages/java/apis/src/test/java/br/com/brasilinterface/apis/ClientTest.java", UA),
    ),
    "ruby": (
        ("packages/ruby/brasil_interface.gemspec", r'^\s*spec\.version = "([^"]+)"'),
        ("packages/ruby/Gemfile.lock", r"^    brasil_interface \(([^)]+)\)$"),
    ),
    "ruby-apis": (
        ("packages/ruby/apis/brasil_interface-apis.gemspec", r'^\s*spec\.version = "([^"]+)"'),
        ("packages/ruby/Gemfile.lock", r"^    brasil_interface-apis \(([^)]+)\)$"),
        ("packages/ruby/apis/lib/brasil_interface/apis/http.rb", r'^\s*VERSION = "([^"]+)"'),
    ),
    "dart": (
        ("packages/dart/pubspec.yaml", r"^version: (\S+)$"),
        ("packages/dart/CHANGELOG.md", CHANGELOG),
    ),
    "dart-apis": (
        ("packages/dart/apis/pubspec.yaml", r"^version: (\S+)$"),
        ("packages/dart/apis/CHANGELOG.md", CHANGELOG),
        ("packages/dart/apis/README.md", UA),
        ("packages/dart/apis/lib/src/http.dart", r"^const String version = '([^']+)'"),
        ("packages/dart/apis/test/http_test.dart", UA),
    ),
    "elixir": (("packages/elixir/mix.exs", r'^\s*version: "([^"]+)"'),),
    "elixir-apis": (
        ("packages/elixir/apis/mix.exs", r'^\s*version: "([^"]+)"'),
        ("packages/elixir/apis/lib/brasil_interface/apis/http.ex", r'^\s*@version "([^"]+)"'),
        ("packages/elixir/apis/test/brasil_interface/http_test.exs", UA),
    ),
    # composer.json has no version field; Packagist takes the version from the mirror's git tag.
    "php-apis": (
        ("packages/php/apis/src/Internal/Http.php", r"const VERSION = '([^']+)'"),
        ("packages/php/apis/tests/BrasilApiTest.php", UA),
        ("packages/php/apis/tests/CepTest.php", UA),
    ),
}

# A Go module's tag is its release: <directory>/v<version>. It has no manifest version and starts no release.yml run.
GO_MODULES: dict[str, str] = {
    "go": "packages/go/brasilinterface",
    "go-apis": "packages/go/brasilinterface-apis",
}
GO_VERSIONS: dict[str, tuple[tuple[str, str], ...]] = {
    "go": (),
    "go-apis": (
        ("packages/go/brasilinterface-apis/internal/client/client.go", UA),
        ("packages/go/brasilinterface-apis/internal/client/client_test.go", UA),
    ),
}
# Packages that share one version line, so they are released together.
SHARED_VERSION: tuple[tuple[str, ...], ...] = (("rust-core", "rust-apis", "rust-cli"), ("java", "java-apis"))

# Packages whose version comes only from the tag, with the reason. Every package in PACKAGES is in exactly one of
# MANIFEST_VERSIONS and TAG_ONLY; a test fails otherwise. Go modules have no release job: they are in GO_MODULES.
TAG_ONLY: dict[str, str] = {
    "php": "composer.json has no version field; Packagist takes the version from the mirror's git tag",
}


class ReleaseError(Exception):
    """The release is refused; the message says why. Each refusal has its own subclass."""


class BadTagError(ReleaseError):
    """The tag is not <id>-v<X.Y.Z>."""


class UnknownPackageError(ReleaseError):
    """The tag names an id that is not in PACKAGES."""


class NotAllowedError(ReleaseError):
    """The id is not listed in release/allowed.json."""


class GuardOnError(ReleaseError):
    """The manifest still holds its publish guard."""


class VersionError(ReleaseError):
    """A manifest or pin names another version than the tag, or does not name exactly one version."""


def tag_of(pkg_id: str, version: str) -> str:
    """Return the git tag that releases a package or a Go module."""
    return f"{GO_MODULES[pkg_id]}/v{version}" if pkg_id in GO_MODULES else f"{pkg_id}-v{version}"


def read_versions(pkg_id: str, root: Path) -> list[tuple[str, str]]:
    """Return (file, version) for every version that MANIFEST_VERSIONS or GO_VERSIONS names for the package."""
    found: list[tuple[str, str]] = []
    for path, pattern in MANIFEST_VERSIONS.get(pkg_id) or GO_VERSIONS.get(pkg_id, ()):
        matches = re.findall(pattern, (root / path).read_text(encoding="utf-8"), re.MULTILINE)
        if len(matches) != 1:
            msg = f"{path} must name exactly one version with {pattern!r}, found {len(matches)}"
            raise VersionError(msg)
        found.append((path, str(matches[0])))
    return found


def check_versions(pkg_id: str, wanted: str, root: Path) -> None:
    """Raise VersionError unless every place that names the package's version says the wanted one."""
    for path, version in read_versions(pkg_id, root):
        if version != wanted:
            msg = f"{path} says {version}, the tag says {wanted}"
            raise VersionError(msg)


def check(tag: str, root: Path) -> dict[str, str]:
    """Return the release outputs for a tag, or raise ReleaseError when the guards say no."""
    match = TAG.fullmatch(tag)
    if match is None:
        msg = f"tag {tag!r} is not <id>-v<X.Y.Z>"
        raise BadTagError(msg)
    pkg_id = match["id"]
    pkg = PACKAGES.get(pkg_id)
    if pkg is None:
        msg = f"unknown package id {pkg_id!r}"
        raise UnknownPackageError(msg)
    allowed: list[str] = json.loads((root / ALLOWED).read_text(encoding="utf-8"))
    if pkg_id not in allowed:
        msg = f"{pkg_id} is not in {ALLOWED}"
        raise NotAllowedError(msg)
    if pkg.guard_file is not None and pkg.guard_text in (root / pkg.guard_file).read_text(encoding="utf-8"):
        msg = f"{pkg.guard_file} still holds the publish guard {pkg.guard_text!r}"
        raise GuardOnError(msg)
    check_versions(pkg_id, match["version"], root)
    return {"id": pkg_id, "registry": pkg.registry, "dir": pkg.dir, "version": match["version"]}


def main(argv: list[str]) -> int:
    """Run the guard from the command line and return its exit status."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tag")
    parser.add_argument("--root", type=Path, default=Path())
    args = parser.parse_args(argv)
    try:
        outputs = check(args.tag, args.root)
    except ReleaseError as error:
        sys.stderr.write(f"release refused: {error}\n")
        return 1
    for key, value in outputs.items():
        sys.stdout.write(f"{key}={value}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
