"""Ask the public registries whether a version is out, and whether it is the same files as ours.

Usage: release_registry.py check <id> <version> --dist PATH    before a publish step: prints published=true or false
       release_registry.py wait <id> <version> --minutes N     until every place that must show the version does
       release_registry.py npm-publisher <package> ...         in a release job: is npm's trusted publisher in place?

A published version is final, so check fails when the registry holds other content, and never guesses: any answer but
"here" or "not here" is an error. --dist is the build's output folder; for pub.dev it is the package source, because
pub packs the source itself. Needs curl. A token goes to curl on stdin, never in its argv.
"""

import argparse
import base64
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import zipfile
from collections.abc import Callable
from pathlib import Path
from typing import Any
from urllib.parse import quote

REPO = "brasil-interface/brasil-interface"
CLI_NPM = tuple(
    f"@brasil-interface/brasili{suffix}"
    for suffix in ("-linux-x64", "-linux-arm64", "-darwin-arm64", "-darwin-x64", "-win32-x64", "")
)
# (registry, name) of every package id: the place its publish job writes to.
NAMES: dict[str, tuple[str, str]] = {
    "ts": ("npm", "@brasil-interface/core"),
    "ts-apis": ("npm", "@brasil-interface/apis"),
    "python": ("pypi", "brasil-interface"),
    "python-apis": ("pypi", "brasil-interface-apis"),
    "rust-core": ("crates", "brasil_interface"),
    "rust-apis": ("crates", "brasil_interface_apis"),
    "rust-cli": ("crates", "brasili"),
    "csharp": ("nuget", "brasilinterface"),
    "csharp-apis": ("nuget", "brasilinterface.apis"),
    "java": ("maven", "core"),
    "java-apis": ("maven", "apis"),
    "ruby": ("rubygems", "brasil_interface"),
    "ruby-apis": ("rubygems", "brasil_interface-apis"),
    "dart": ("pub", "brasil_interface"),
    "dart-apis": ("pub", "brasil_interface_apis"),
    "elixir": ("hex", "brasil_interface"),
    "elixir-apis": ("hex", "brasil_interface_apis"),
    "php": ("packagist", "brasil-interface/core"),
    "php-apis": ("packagist", "brasil-interface/apis"),
    "go": ("go", "packages/go/brasilinterface"),
    "go-apis": ("go", "packages/go/brasilinterface-apis"),
}
# More places the package must show up in before it counts as released.
ALSO: dict[str, tuple[tuple[str, str], ...]] = {
    "java": (("maven", "parent"),),
    "rust-cli": (*(("npm", name) for name in CLI_NPM), ("github", "rust-cli"), ("homebrew", "brasili")),
}
OK, CREATED, NOT_FOUND, GONE = 200, 201, 404, 410


class RegistryError(Exception):
    """The registry gave no usable answer, or not the one the release needs."""


class MismatchError(RegistryError):
    """The version is out with other content. It is final: only a new version can fix it."""


def curl(url: str, token: str = "", method: str = "GET") -> tuple[int, bytes]:
    """Return the status and body of a request, trying again on network errors and 5xx."""
    config = f'header = "Authorization: Bearer {token}"\n' if token else ""
    with tempfile.TemporaryDirectory() as folder:
        body = Path(folder) / "body"
        command = ["curl", "-sSL", "--max-time", "120", "--retry", "4", "-X", method, "-K", "-", "-o", str(body)]
        done = subprocess.run(
            [*command, "-w", "%{http_code}", url], input=config, capture_output=True, text=True, check=False
        )
        if done.returncode != 0:
            msg = f"{url}: {done.stderr.strip()}"
            raise RegistryError(msg)
        return int(done.stdout), body.read_bytes() if body.exists() else b""


def get(url: str, token: str = "") -> bytes | None:
    """Return the body, or None when the registry says there is no such thing. Anything else is an error."""
    status, body = curl(url, token)
    if status == NOT_FOUND:
        return None
    if status != OK:
        msg = f"{url} answered {status}; not guessing, run again later"
        raise RegistryError(msg)
    return body


def get_json(url: str, token: str = "") -> dict[str, Any] | None:
    """Return the parsed JSON object, or None for a 404."""
    body = get(url, token)
    return None if body is None else json.loads(body)


def files(dist: Path) -> list[Path]:
    """Return the files the build made, and refuse an empty folder, which would match anything."""
    found = sorted(path for path in dist.rglob("*") if path.is_file())
    if not found:
        msg = f"{dist} holds no file to compare"
        raise RegistryError(msg)
    return found


def same(place: str, theirs: str, ours: str) -> None:
    """Raise MismatchError unless both digests are equal."""
    if theirs != ours:
        msg = f"{place} is out with other content (registry {theirs}, ours {ours}). Release a new version."
        raise MismatchError(msg)


def sha256(data: bytes) -> str:
    """Return the SHA-256 of the data, in hex."""
    return hashlib.sha256(data).hexdigest()


def one_file(name: str, version: str, theirs: str, dist: Path, ours: Callable[[bytes], str] = sha256) -> None:
    """Compare the registry's digest with the one file the build made."""
    [file] = files(dist)
    same(f"{name} {version}", theirs, ours(file.read_bytes()))


def npm_integrity(data: bytes) -> str:
    """Return npm's dist.integrity of a tarball."""
    return "sha512-" + base64.b64encode(hashlib.sha512(data).digest()).decode()


def npm(name: str, version: str, dist: Path | None) -> bool:
    """Compare dist.integrity with the tarball."""
    found = get_json(f"https://registry.npmjs.org/{quote(name, safe='@')}/{version}")
    if found and dist:
        one_file(name, version, found["dist"]["integrity"], dist, npm_integrity)
    return found is not None


def pypi(name: str, version: str, dist: Path | None) -> bool:
    """Compare every file that is up. A version with only some of our files is not out yet: the rest can follow."""
    found = get_json(f"https://pypi.org/pypi/{name}/{version}/json")
    if found is None:
        return False
    theirs = {str(file["filename"]): str(file["digests"]["sha256"]) for file in found["urls"]}
    if dist is None:
        return bool(theirs)
    ours = {file.name: sha256(file.read_bytes()) for file in files(dist)}
    for file, digest in theirs.items():
        same(file, digest, ours.get(file, "no such file"))
    return theirs.keys() == ours.keys()


def crates(name: str, version: str, dist: Path | None) -> bool:
    """Compare the index checksum with the .crate."""
    index = get(f"https://index.crates.io/{name[:2]}/{name[2:4]}/{name}")
    lines = [json.loads(line) for line in (index or b"").splitlines()]
    found = next((line for line in lines if line["vers"] == version), None)
    if found and dist:
        one_file(name, version, found["cksum"], dist)
    return found is not None


def rubygems(name: str, version: str, dist: Path | None) -> bool:
    """Compare the gem's SHA-256."""
    found = get_json(f"https://rubygems.org/api/v2/rubygems/{name}/versions/{version}.json")
    if found and dist:
        one_file(name, version, found["sha"], dist)
    return found is not None


def nupkg_digest(data: bytes) -> str:
    """Digest a .nupkg by its entries, without the signature that nuget.org adds to each package."""
    with zipfile.ZipFile(io.BytesIO(data)) as package:
        entries = sorted(name for name in package.namelist() if name != ".signature.p7s")
        return sha256("".join(f"{name} {sha256(package.read(name))}\n" for name in entries).encode())


def nuget(name: str, version: str, dist: Path | None) -> bool:
    """Compare the package's entries."""
    found = get(f"https://api.nuget.org/v3-flatcontainer/{name}/{version}/{name}.{version}.nupkg")
    if found and dist:
        one_file(name, version, nupkg_digest(found), dist, nupkg_digest)
    return found is not None


def maven(name: str, version: str, dist: Path | None) -> bool:
    """Say whether the pom is on Maven Central. release.yml compares the bundle's files itself."""
    if dist:
        msg = "the Maven job compares its own files"
        raise RegistryError(msg)
    return (
        get(f"https://repo1.maven.org/maven2/br/com/brasil-interface/{name}/{version}/{name}-{version}.pom") is not None
    )


def pub_files(source: Path) -> dict[str, str]:
    """Map each file pub would pack to its SHA-256: not hidden files, pubspec.lock or what .pubignore names."""
    with tempfile.TemporaryDirectory() as folder:
        copy = Path(folder) / "package"
        shutil.copytree(source, copy, ignore=shutil.ignore_patterns(".git"))
        for ignore in copy.rglob(".pubignore"):
            ignore.replace(ignore.with_name(".gitignore"))
        subprocess.run(["git", "init", "-q", str(copy)], check=True)
        command = ["git", "-C", str(copy), "ls-files", "-z", "--others", "--exclude-standard"]
        names = subprocess.run(command, capture_output=True, text=True, check=True).stdout.split("\0")
        return {
            name: sha256((copy / name).read_bytes())
            for name in names
            if name and name != "pubspec.lock" and not any(part.startswith(".") for part in Path(name).parts)
        }


def pub(name: str, version: str, dist: Path | None) -> bool:
    """Compare the published archive with the files pub would pack from the source: the same names and bytes."""
    found = get_json(f"https://pub.dev/api/packages/{name}/versions/{version}")
    if found and dist:
        with tarfile.open(fileobj=io.BytesIO(get(found["archive_url"]) or b"")) as archive:
            theirs = {
                member.name: sha256(file.read())
                for member in archive.getmembers()
                if member.isfile() and (file := archive.extractfile(member))
            }
        ours = pub_files(dist)
        for file in sorted(theirs.keys() | ours.keys()):
            same(f"{name} {version} {file}", theirs.get(file, "no such file"), ours.get(file, "no such file"))
    return found is not None


def hexpm(name: str, version: str, dist: Path | None) -> bool:
    """Compare the package tarball's SHA-256."""
    found = get_json(f"https://hex.pm/api/packages/{name}/releases/{version}")
    if found and dist:
        one_file(name, version, found["checksum"], dist)
    return found is not None


def packagist(name: str, version: str, dist: Path | None) -> bool:
    """Say whether Packagist lists the version. release.yml compares the mirror's git tree itself."""
    if dist:
        msg = "the Packagist job compares the mirror's tree"
        raise RegistryError(msg)
    found = get_json(f"https://repo.packagist.org/p2/{name}.json")
    return found is not None and any(item["version"] == f"v{version}" for item in found["packages"][name])


def go(name: str, version: str, dist: Path | None) -> bool:
    """Say whether the Go proxy serves the module. Ask only after the tag exists: the proxy remembers a miss."""
    if dist:
        msg = "a Go module is its git tag; there is no file to compare"
        raise RegistryError(msg)
    # The proxy answers 410 as well as 404 for a version it does not have.
    status, _ = curl(f"https://proxy.golang.org/github.com/{REPO}/{name}/@v/v{version}.info")
    if status not in (OK, NOT_FOUND, GONE):
        msg = f"proxy.golang.org answered {status} for {name}"
        raise RegistryError(msg)
    return status == OK


def github(name: str, version: str, dist: Path | None) -> bool:
    """Say whether the GitHub release is published. release.yml compares its files itself."""
    del dist
    url = f"https://api.github.com/repos/{REPO}/releases/tags/{name}-v{version}"
    return get(url, os.environ.get("GH_TOKEN", "")) is not None


def homebrew(name: str, version: str, dist: Path | None) -> bool:
    """Say whether the tap's formula is at the version."""
    del dist
    formula = get(f"https://raw.githubusercontent.com/brasil-interface/homebrew-tap/HEAD/Formula/{name}.rb")
    return f'version "{version}"' in (formula or b"").decode()


REGISTRIES: dict[str, Callable[[str, str, Path | None], bool]] = {
    "npm": npm,
    "pypi": pypi,
    "crates": crates,
    "rubygems": rubygems,
    "nuget": nuget,
    "maven": maven,
    "pub": pub,
    "hex": hexpm,
    "packagist": packagist,
    "go": go,
    "github": github,
    "homebrew": homebrew,
}


def missing(pkg_id: str, version: str) -> list[str]:
    """Return the places that do not show the version yet."""
    places = (NAMES[pkg_id], *ALSO.get(pkg_id, ()))
    return [f"{registry} {name}" for registry, name in places if not REGISTRIES[registry](name, version, None)]


def check(pkg_id: str, version: str, dist: Path) -> bool:
    """Say whether the package is out with our content, or raise when it is out with other content."""
    registry, name = NAMES[pkg_id]
    return REGISTRIES[registry](name, version, dist)


def wait(pkg_id: str, version: str, minutes: int) -> None:
    """Return once the package's own registry shows the version. A passing registry error only costs a round."""
    registry, name = NAMES[pkg_id]
    deadline = time.monotonic() + minutes * 60
    while True:
        try:
            if REGISTRIES[registry](name, version, None):
                return
            state = "not there yet"
        except RegistryError as error:
            state = str(error)
        sys.stdout.write(f"{registry} {name} {version}: {state}\n")
        sys.stdout.flush()
        if time.monotonic() > deadline:
            msg = f"{name} {version} was not on {registry} after {minutes} minutes. Fix its release, then re-run."
            raise RegistryError(msg)
        time.sleep(30)


def npm_used_publisher(name: str) -> bool:
    """Say whether npm's latest version came from a trusted publisher. Public, so it needs no token."""
    found = get_json(f"https://registry.npmjs.org/{quote(name, safe='@')}/latest")
    return found is not None and "trustedPublisher" in found.get("_npmUser", {})


def npm_publisher(names: list[str]) -> None:
    """Trade this job's OIDC token for an npm token, as `npm publish` does. npm refuses when no publisher matches.

    It proves the publisher exists and names this workflow and environment. npm does not say here whether the
    publisher allows `npm publish` or only `npm stage publish`. The npm token is not used and expires by itself.
    """
    url, bearer = os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"], os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"]
    identity = get_json(f"{url}&audience=npm:registry.npmjs.org", bearer)
    if identity is None:
        msg = "GitHub gave no OIDC token; the job needs id-token: write"
        raise RegistryError(msg)
    refused: list[str] = []
    for name in names:
        exchange = f"https://registry.npmjs.org/-/npm/v1/oidc/token/exchange/package/{quote(name, safe='@')}"
        status, body = curl(exchange, identity["value"], "POST")
        if status not in (OK, CREATED):
            refused.append(f"{name} ({status} {body.decode(errors='replace')[:200]})")
    if refused:
        msg = (
            f"npm has no trusted publisher for: {', '.join(refused)}. On npmjs.com open each package's Settings > "
            "Trusted publishing, delete an expired entry, and add GitHub Actions, brasil-interface/brasil-interface, "
            "workflow release.yml, environment release, with `npm publish` allowed. Then re-run the failed jobs."
        )
        raise RegistryError(msg)


def main(argv: list[str]) -> int:
    """Run one command and return its exit status."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("check", "wait"):
        command = commands.add_parser(name)
        command.add_argument("id", choices=NAMES)
        command.add_argument("version")
        if name == "check":
            command.add_argument("--dist", type=Path, required=True)
        else:
            command.add_argument("--minutes", type=int, required=True)
    commands.add_parser("npm-publisher").add_argument("packages", nargs="+")
    args = parser.parse_args(argv)
    try:
        if args.command == "check":
            sys.stdout.write(f"published={str(check(args.id, args.version, args.dist)).lower()}\n")
        elif args.command == "wait":
            wait(args.id, args.version, args.minutes)
        else:
            npm_publisher(args.packages)
    except RegistryError as error:
        sys.stderr.write(f"::error::{error}\n")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
