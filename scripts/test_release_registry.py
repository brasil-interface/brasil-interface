"""Tests of the registry checks: the same files pass, other files stop the release, and no answer is guessed."""

import hashlib
import io
import json
import tarfile
import zipfile
from pathlib import Path

import pytest
import release_registry as registry
from release_guard import GO_MODULES, PACKAGES
from release_registry import MismatchError, RegistryError, check, missing

OURS = b"our build"
VERSION = "1.1.0"
Answers = dict[str, tuple[int, bytes]]


@pytest.fixture
def web(monkeypatch: pytest.MonkeyPatch) -> Answers:
    """Answer each request from this table, by a part of its URL. Anything else is a 404."""
    answers: Answers = {}

    def curl(url: str, token: str = "", method: str = "GET") -> tuple[int, bytes]:
        del token, method
        return next((answer for part, answer in answers.items() if part in url), (404, b""))

    monkeypatch.setattr(registry, "curl", curl)
    return answers


@pytest.fixture
def dist(tmp_path: Path) -> Path:
    (tmp_path / "file").write_bytes(OURS)
    return tmp_path


def answer(pkg_id: str, content: bytes) -> bytes:
    """Return what the package's registry says about a version that holds this content."""
    digest = hashlib.sha256(content).hexdigest()
    match registry.NAMES[pkg_id][0]:
        case "npm":
            return json.dumps({"dist": {"integrity": registry.npm_integrity(content)}}).encode()
        case "pypi":
            return json.dumps({"urls": [{"filename": "file", "digests": {"sha256": digest}}]}).encode()
        case "crates":
            old, new = {"vers": "1.0.0", "cksum": "old"}, {"vers": VERSION, "cksum": digest}
            return f"{json.dumps(old)}\n{json.dumps(new)}\n".encode()
        case "rubygems":
            return json.dumps({"sha": digest}).encode()
        case _:
            return json.dumps({"checksum": digest}).encode()


def test_every_package_has_a_name_on_the_registry_that_publishes_it() -> None:
    assert {pkg_id: kind for pkg_id, (kind, _) in registry.NAMES.items()} == {
        **{pkg_id: pkg.registry for pkg_id, pkg in PACKAGES.items()},
        **dict.fromkeys(GO_MODULES, "go"),
    }


@pytest.mark.parametrize("pkg_id", ["ts", "python", "rust-core", "ruby", "elixir"])
def test_same_files_are_published_other_files_stop_and_no_answer_is_an_error(
    web: Answers, dist: Path, pkg_id: str
) -> None:
    assert check(pkg_id, VERSION, dist) is False
    web["https://"] = (200, answer(pkg_id, OURS))
    assert check(pkg_id, VERSION, dist) is True
    web["https://"] = (200, answer(pkg_id, b"another build"))
    with pytest.raises(MismatchError):
        check(pkg_id, VERSION, dist)
    web["https://"] = (503, b"")
    with pytest.raises(RegistryError, match="503"):
        check(pkg_id, VERSION, dist)


def test_half_of_a_pypi_release_can_be_finished(web: Answers, dist: Path) -> None:
    web["https://"] = (200, answer("python", OURS))
    (dist / "second").write_bytes(b"not up yet")
    assert check("python", VERSION, dist) is False


def test_an_empty_build_folder_matches_nothing(web: Answers, tmp_path: Path) -> None:
    web["https://"] = (200, answer("python", OURS))
    with pytest.raises(RegistryError, match="no file"):
        check("python", VERSION, tmp_path)


def nupkg(entries: dict[str, bytes]) -> bytes:
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as package:
        for name, content in entries.items():
            package.writestr(name, content)
    return data.getvalue()


def test_nuget_ignores_only_the_signature_nuget_org_adds(web: Answers, tmp_path: Path) -> None:
    (tmp_path / "a.nupkg").write_bytes(nupkg({"lib/a.dll": OURS}))
    web["nuget.org"] = (200, nupkg({"lib/a.dll": OURS, ".signature.p7s": b"signed"}))
    assert check("csharp", VERSION, tmp_path) is True
    web["nuget.org"] = (200, nupkg({"lib/a.dll": OURS, "lib/b.dll": b"extra"}))
    with pytest.raises(MismatchError):
        check("csharp", VERSION, tmp_path)


def test_pub_compares_each_published_file_with_the_source(web: Answers, dist: Path) -> None:
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w:gz") as archive:
        member = tarfile.TarInfo("file")
        member.size = len(OURS)
        archive.addfile(member, io.BytesIO(OURS))
    web["/api/packages/"] = (200, json.dumps({"archive_url": "https://pub.dev/archive"}).encode())
    web["pub.dev/archive"] = (200, data.getvalue())
    assert check("dart", VERSION, dist) is True
    (dist / ".pubignore").write_text("/apis/\n", encoding="utf-8")
    (dist / "apis").mkdir()
    (dist / "apis" / "other").write_bytes(b"left out on purpose")
    assert check("dart", VERSION, dist) is True
    (dist / "forgotten").write_bytes(b"not in the archive")
    with pytest.raises(MismatchError, match="forgotten"):
        check("dart", VERSION, dist)
    (dist / "forgotten").unlink()
    (dist / "file").write_bytes(b"another source")
    with pytest.raises(MismatchError):
        check("dart", VERSION, dist)


def test_the_cli_is_out_only_when_every_place_shows_it(web: Answers) -> None:
    web["index.crates.io"] = (200, answer("rust-cli", OURS))
    web["registry.npmjs.org"] = (200, b"{}")
    web["api.github.com"] = (200, b"{}")
    web["homebrew-tap"] = (200, b'  version "1.0.0"\n')
    assert missing("rust-cli", VERSION) == ["homebrew brasili"]
    web["homebrew-tap"] = (200, f'  version "{VERSION}"\n'.encode())
    assert missing("rust-cli", VERSION) == []


def test_waiting_ends_with_an_error_when_the_version_never_comes(web: Answers) -> None:
    with pytest.raises(RegistryError, match="after 0 minutes"):
        registry.wait("rust-core", VERSION, 0)
    web["index.crates.io"] = (200, answer("rust-core", OURS))
    registry.wait("rust-core", VERSION, 0)


def test_a_missing_npm_publisher_says_what_to_register(web: Answers, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("ACTIONS_ID_TOKEN_REQUEST_URL", "https://actions/token?v=1")
    monkeypatch.setenv("ACTIONS_ID_TOKEN_REQUEST_TOKEN", "request")
    web["https://actions/token"] = (200, b'{"value": "identity"}')
    web["exchange/package/@brasil-interface%2Fcore"] = (201, b'{"token": "npm"}')
    registry.npm_publisher(["@brasil-interface/core"])
    with pytest.raises(
        RegistryError, match=r"@brasil-interface/apis \(404 .*workflow release\.yml, environment release"
    ):
        registry.npm_publisher(["@brasil-interface/core", "@brasil-interface/apis"])


def test_a_token_never_reaches_the_command_line(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    fake = tmp_path / "curl"
    fake.write_text(f'#!/bin/sh\necho "$@" > {tmp_path}/argv\ncat > {tmp_path}/stdin\nprintf 200\n', encoding="utf-8")
    fake.chmod(0o755)
    monkeypatch.setenv("PATH", str(tmp_path), prepend=":")
    assert registry.curl("https://example.org", "hidden") == (200, b"")
    assert "hidden" not in (tmp_path / "argv").read_text(encoding="utf-8")
    assert "Bearer hidden" in (tmp_path / "stdin").read_text(encoding="utf-8")
