"""Tests of the release train on a fake GitHub: order, resume, the npm stop, who approves, and the workflow files."""

import json
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import pytest
import release_registry as registry
import release_train as train
from release_bump import ALL, PLAN
from release_guard import GO_MODULES, read_versions
from release_train import Plan, TrainError

ROOT = Path(__file__).resolve().parent.parent
WORKFLOWS = ROOT / ".github" / "workflows"
SHA, OTHER = "a" * 40, "b" * 40
VERSION = read_versions("ts", ROOT)[0][1]
PLAN_ALL = Plan(VERSION, ALL, SHA)


@dataclass
class GitHub:
    """What the fake GitHub holds. A pushed tag starts a run at once, as the real one does, except for Go."""

    tags: dict[str, str] = field(default_factory=dict[str, str])
    pushed: list[str] = field(default_factory=list[str])
    conclusions: dict[str, str] = field(default_factory=dict[str, str])
    npm: str = "success"
    reviewers: set[str] = field(default_factory=lambda: {"release-train", "release-manual"})
    approvals: list[dict[str, Any]] = field(default_factory=list[dict[str, Any]])
    installs: dict[str, str] = field(default_factory=dict[str, str])
    train_path: str = train.TRAIN
    train_repo: str = train.REPO

    def push_tag(self, tag: str, sha: str) -> None:
        self.pushed.append(tag)
        self.tags[tag] = sha

    def run(self, tag: str) -> dict[str, Any]:
        conclusion = self.conclusions.get(tag, "success")
        status = "in_progress" if conclusion == "running" else "completed"
        return {
            "id": 1,
            "head_branch": tag,
            "status": status,
            "conclusion": conclusion,
            "html_url": f"https://run/{tag}",
        }

    def api(self, path: str) -> dict[str, Any]:
        if path.startswith("environments"):
            rule = {"type": "required_reviewers", "reviewers": ["pietro"]}
            return {"environments": [{"name": name, "protection_rules": [rule]} for name in self.reviewers]}
        if "workflows/release.yml/runs" in path:
            runs = [self.run(tag) for tag, sha in self.tags.items() if not tag.startswith("packages/") and sha in path]
            return {"workflow_runs": runs}
        if "workflows/release-train.yml/runs" in path:
            run = {"id": 7, "path": self.train_path, "head_repository": {"full_name": self.train_repo}}
            return {"workflow_runs": [run]}
        if path.endswith("/approvals"):
            return {"items": self.approvals}
        jobs = [{"name": f"Install / Install check ({name})", "conclusion": end} for name, end in self.installs.items()]
        return {"jobs": [{"name": train.NPM_JOB, "conclusion": self.npm}, *jobs]}


def nothing_missing(_pkg_id: str, _version: str) -> list[str]:
    return []


def not_found(_url: str, _token: str = "", _method: str = "GET") -> tuple[int, bytes]:
    return 404, b""


def found(_url: str, _token: str = "", _method: str = "GET") -> tuple[int, bytes]:
    return 200, b'{"dist": {}}'


@pytest.fixture
def github(monkeypatch: pytest.MonkeyPatch) -> GitHub:
    fake = GitHub()
    monkeypatch.setattr(train, "api", fake.api)
    monkeypatch.setattr(train, "push_tag", fake.push_tag)
    monkeypatch.setattr(train, "remote_tags", lambda: dict(fake.tags))
    monkeypatch.setattr(train, "POLL_SECONDS", 0)
    monkeypatch.setattr(train, "WAIT_MINUTES", 0)
    monkeypatch.setattr(registry, "missing", nothing_missing)
    monkeypatch.setenv("RELEASE_APP_CLIENT_ID", "client")
    for name in ("GITHUB_OUTPUT", "GITHUB_STEP_SUMMARY"):
        monkeypatch.delenv(name, raising=False)
    return fake


@pytest.fixture
def unpublished(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(registry, "curl", not_found)


def approval(environment: str = "release-train", state: str = "approved") -> dict[str, Any]:
    return {"state": state, "environments": [{"name": environment}]}


def test_every_tag_is_created_and_npm_goes_first(github: GitHub) -> None:
    train.push(PLAN_ALL)
    assert github.pushed[:2] == [f"ts-v{VERSION}", f"ts-apis-v{VERSION}"]
    assert sorted(github.pushed) == sorted(PLAN_ALL.tags().values())
    assert f"packages/go/brasilinterface/v{VERSION}" in github.pushed


def test_a_missing_npm_publisher_stops_every_other_tag(github: GitHub) -> None:
    github.npm = "failure"
    with pytest.raises(TrainError, match="no other tag was created"):
        train.push(PLAN_ALL)
    assert github.pushed == [f"ts-v{VERSION}", f"ts-apis-v{VERSION}"]


def test_a_rerun_creates_only_the_tags_that_are_missing(github: GitHub) -> None:
    train.push(PLAN_ALL)
    del github.tags[f"php-v{VERSION}"]
    github.pushed.clear()
    train.push(PLAN_ALL)
    assert github.pushed == [f"php-v{VERSION}"]


def test_a_tag_on_another_commit_stops_before_the_first_push(github: GitHub) -> None:
    github.tags[f"php-apis-v{VERSION}"] = OTHER
    with pytest.raises(TrainError, match=f"php-apis-v{VERSION} is already on"):
        train.push(PLAN_ALL)
    assert github.pushed == []


@pytest.mark.usefixtures("unpublished")
def test_preflight_passes_on_a_good_plan_and_names_unproven_npm_publishers(
    github: GitHub, capsys: pytest.CaptureFixture[str]
) -> None:
    train.preflight(PLAN_ALL, ROOT)
    shown = capsys.readouterr().out
    assert "@brasil-interface/core was never published by a trusted publisher" in shown
    assert "still has a required reviewer" not in shown
    github.reviewers.add("release")
    train.preflight(PLAN_ALL, ROOT)
    assert "environment release still has a required reviewer" in capsys.readouterr().out


@pytest.mark.usefixtures("unpublished")
def test_preflight_lists_every_problem_at_once(github: GitHub, monkeypatch: pytest.MonkeyPatch) -> None:
    github.reviewers.clear()
    github.tags[f"ruby-v{VERSION}"] = OTHER
    monkeypatch.delenv("RELEASE_APP_CLIENT_ID")
    errors = "\n".join(train.preflight_errors(PLAN_ALL, ROOT))
    for part in (
        "release-train has no",
        "release-manual has no",
        "RELEASE_APP_CLIENT_ID",
        f"ruby-v{VERSION} is already",
    ):
        assert part in errors
    wrong = "\n".join(train.preflight_errors(Plan("99.0.0", ("ts", "go-apis"), SHA), ROOT))
    assert "ts: " in wrong
    assert "go-apis: " in wrong


def test_preflight_refuses_a_version_that_is_out_without_its_tag(
    github: GitHub, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(registry, "curl", found)
    plan = Plan(VERSION, ("ts",), SHA)
    assert "already on npm" in "\n".join(train.preflight_errors(plan, ROOT))
    github.tags[f"ts-v{VERSION}"] = SHA
    assert train.preflight_errors(plan, ROOT) == []


def test_one_late_package_does_not_hide_the_others(github: GitHub, capsys: pytest.CaptureFixture[str]) -> None:
    train.push(PLAN_ALL)
    github.conclusions = {f"rust-cli-v{VERSION}": "running", f"ruby-v{VERSION}": "failure"}
    capsys.readouterr()
    with pytest.raises(TrainError, match="not released: rust-cli ruby"):
        train.wait(PLAN_ALL)
    line = next(line for line in capsys.readouterr().out.splitlines() if line.startswith("matrix="))
    checks = {item["check"]: item["ids"] for item in json.loads(line.removeprefix("matrix="))}
    assert set(checks) == set(train.LANGUAGES)
    assert checks["ruby"] == "ruby-apis"


def test_the_report_is_green_only_when_everything_is(github: GitHub, capsys: pytest.CaptureFixture[str]) -> None:
    train.push(PLAN_ALL)
    names = [f"{item['check']}, {item['os']}" for item in train.install_matrix(list(ALL))]
    github.installs = dict.fromkeys(names, "success")
    train.report(PLAN_ALL, "7")
    shown = capsys.readouterr().out
    assert all(f"| {pkg_id} | yes |" in shown for pkg_id in ALL)
    github.installs[names[0]] = "failure"
    with pytest.raises(TrainError, match="not complete"):
        train.report(PLAN_ALL, "7")
    github.installs[names[0]] = "success"
    github.conclusions = {f"dart-v{VERSION}": "failure"}
    with pytest.raises(TrainError, match="not complete"):
        train.report(PLAN_ALL, "7")
    assert f"[re-run its failed jobs](https://run/dart-v{VERSION})" in capsys.readouterr().out


def planned(tmp_path: Path) -> Path:
    (tmp_path / "release").mkdir()
    (tmp_path / PLAN).write_text(json.dumps({"version": "1.1.0", "packages": ["ts"]}), encoding="utf-8")
    return tmp_path


def test_only_an_approved_train_that_planned_the_tag_skips_the_second_approval(github: GitHub, tmp_path: Path) -> None:
    root = planned(tmp_path)
    github.approvals = [approval()]
    assert train.gate("ts-v1.1.0", SHA, root) == "release"
    assert train.gate("ts-apis-v1.1.0", SHA, root) == "release-manual"
    assert train.gate("ts-v1.1.1", SHA, root) == "release-manual"
    for other in (approval(state="rejected"), approval("release")):
        github.approvals = [other]
        assert train.gate("ts-v1.1.0", SHA, root) == "release-manual"


@pytest.mark.parametrize(
    ("path", "repo", "environment"),
    [
        (f"{train.TRAIN}@refs/heads/main", train.REPO, "release"),
        (".github/workflows/ci.yml", train.REPO, "release-manual"),
        (train.TRAIN, "someone/fork", "release-manual"),
    ],
)
def test_only_the_train_of_this_repository_counts(
    github: GitHub, tmp_path: Path, path: str, repo: str, environment: str
) -> None:
    github.approvals, github.train_path, github.train_repo = [approval()], path, repo
    assert train.gate("ts-v1.1.0", SHA, planned(tmp_path)) == environment


def test_a_tag_by_hand_always_meets_a_reviewer(github: GitHub, tmp_path: Path) -> None:
    assert train.gate("ts-v1.1.0", SHA, tmp_path) == "release-manual"
    github.reviewers = {"release"}
    assert train.gate("ts-v1.1.0", SHA, tmp_path) == "release"
    github.reviewers = set()
    with pytest.raises(TrainError, match="no train approval"):
        train.gate("ts-v1.1.0", SHA, tmp_path)


def jobs(name: str) -> dict[str, str]:
    body = (WORKFLOWS / name).read_text(encoding="utf-8").split("\njobs:\n", 1)[1]
    parts = re.split(r"^  ([\w-]+):\n", body, flags=re.MULTILINE)
    return dict(zip(parts[1::2], parts[2::2], strict=True))


def test_no_publish_job_runs_without_the_approval() -> None:
    publish = {name: body for name, body in jobs("release.yml").items() if name.startswith("publish-")}
    assert len(publish) == 12
    for name, body in publish.items():
        needs = re.search(r"^    needs: \[(.+)\]$", body, re.MULTILINE)
        assert needs, name
        assert "approve" in needs[1].split(", "), name
        assert re.search(r"^    environment: .*release", body, re.MULTILINE), name


def test_the_workflows_use_the_names_the_scripts_read() -> None:
    assert f"    name: {train.NPM_JOB}\n" in jobs("release.yml")["npm-publisher"]
    tags = jobs("release-train.yml")["tags"]
    assert f"    environment: {train.TRAIN_ENVIRONMENT}\n" in tags
    assert "create-github-app-token" in tags
    others = [body for name, body in jobs("release-train.yml").items() if name != "tags"]
    assert not any("id-token" in body or "environment:" in body for body in others)
    assert "name: Install check (${{ matrix.check }}, ${{ matrix.os }})" in jobs("install-check.yml")["install"]


def test_the_install_checks_run_without_a_plan_cover_every_package() -> None:
    text = (WORKFLOWS / "install-check.yml").read_text(encoding="utf-8")
    found = re.search(r"inputs\.matrix \|\| '(\[.*?\])'", text, re.DOTALL)
    assert found
    assert json.loads(found[1]) == train.install_matrix(list(ALL))
    assert {pkg_id for ids in train.LANGUAGES.values() for pkg_id in ids} | {"rust-cli"} == set(ALL)
    assert set(GO_MODULES) < set(ALL)
