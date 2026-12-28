"""The steps of release-train.yml, and the approval rule of release.yml (docs/ci-security.md, "Releases").

Usage: release_train.py preflight    before the approval: is the plan releasable? Changes nothing
       release_train.py push         after it: create the tags, npm's first
       release_train.py wait         until every package is public or its release failed; prints matrix=<json>
       release_train.py report       the result of every package
       release_train.py gate <tag>   in release.yml: prints environment=<name>, the one that must approve this tag

The plan is release/plan.json, which release_bump.py writes. Every command but push only reads. Each can run again:
push keeps a tag that is already on this commit and stops, before it creates any, when a tag is on another commit.
Needs gh with GH_TOKEN, and for push also APP_TOKEN, the token that may create release tags.
"""

import base64
import json
import os
import subprocess
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import release_registry as registry
from release_bump import PLAN
from release_guard import GO_MODULES, ReleaseError, check, check_versions, tag_of

REPO = registry.REPO
TRAIN = ".github/workflows/release-train.yml"
TRAIN_ENVIRONMENT = "release-train"
NPM = ("ts", "ts-apis")
NPM_JOB = "npm trusted publisher"
POLL_SECONDS = 30
RUN_START_MINUTES = 10
# The App's token lives one hour, and both npm tags may use all of this.
NPM_MINUTES = 20
# Under GitHub's 6 hours for one job. A re-run of the failed job waits again and needs no new approval.
WAIT_MINUTES = 330
# The install check of each language, and the packages it installs.
LANGUAGES: dict[str, tuple[str, ...]] = {
    "ts": ("ts", "ts-apis"),
    "python": ("python", "python-apis"),
    "rust": ("rust-core", "rust-apis"),
    "java": ("java", "java-apis"),
    "csharp": ("csharp", "csharp-apis"),
    "php": ("php", "php-apis"),
    "ruby": ("ruby", "ruby-apis"),
    "dart": ("dart", "dart-apis"),
    "elixir": ("elixir", "elixir-apis"),
    "go": ("go", "go-apis"),
}
CLI_SYSTEMS = ("ubuntu-24.04", "macos-15", "windows-2025")


class TrainError(ReleaseError):
    """The train stops; the message says what to do."""


@dataclass(frozen=True)
class Plan:
    """What release/plan.json asks for, and the commit it is on."""

    version: str
    packages: tuple[str, ...]
    sha: str

    def tags(self) -> dict[str, str]:
        """Map each package id to its tag."""
        return {pkg_id: tag_of(pkg_id, self.version) for pkg_id in self.packages}


def read_plan(root: Path, sha: str) -> Plan:
    """Read the plan of the checked-out commit."""
    data = json.loads((root / PLAN).read_text(encoding="utf-8"))
    return Plan(data["version"], tuple(data["packages"]), sha)


def api(path: str) -> dict[str, Any]:
    """Return a GitHub API answer about this repository. `path` starts after repos/<owner>/<repo>/."""
    done = subprocess.run(["gh", "api", f"repos/{REPO}/{path}"], capture_output=True, text=True, check=False)
    if done.returncode != 0:
        msg = f"GitHub API {path}: {done.stderr.strip()}"
        raise TrainError(msg)
    # The approvals answer is a bare list; everything else is an object.
    return json.loads(done.stdout if done.stdout.lstrip().startswith("{") else f'{{"items": {done.stdout}}}')


def has_reviewer(environment: str) -> bool:
    """Say whether the environment exists and a person must approve its jobs."""
    found = {item["name"]: item for item in api("environments?per_page=100")["environments"]}
    rules = found.get(environment, {}).get("protection_rules", [])
    return any(rule["type"] == "required_reviewers" and rule["reviewers"] for rule in rules)


def remote_tags() -> dict[str, str]:
    """Map every tag on GitHub to its commit."""
    command = ["git", "ls-remote", "--tags", f"https://github.com/{REPO}.git"]
    lines = subprocess.run(command, capture_output=True, text=True, check=True).stdout.splitlines()
    pairs = [line.split("\t") for line in lines]
    # An annotated tag has a second line, <tag>^{}, with the commit; it comes later and wins.
    return {ref.removeprefix("refs/tags/").removesuffix("^{}"): sha for sha, ref in pairs}


def release_runs(sha: str) -> dict[str, dict[str, Any]]:
    """Map each tag to its newest release.yml run on this commit. One request for all: the token has an hourly limit."""
    runs = api(f"actions/workflows/release.yml/runs?event=push&head_sha={sha}&per_page=100")["workflow_runs"]
    return {run["head_branch"]: run for run in reversed(runs)}


def misplaced(plan: Plan, tags: dict[str, str]) -> list[str]:
    """Name every planned tag that is already on another commit."""
    return [
        f"tag {tag} is already on {tags[tag][:12]}, not on this commit. That version is taken: plan a new one."
        for tag in plan.tags().values()
        if tags.get(tag, plan.sha) != plan.sha
    ]


def preflight_errors(plan: Plan, root: Path) -> list[str]:
    """Return every reason this release would fail, found without changing anything."""
    errors = [
        f"environment {name} has no required reviewer (docs/ci-security.md, Settings)"
        for name in (TRAIN_ENVIRONMENT, "release-manual")
        if not has_reviewer(name)
    ]
    if not os.environ.get("RELEASE_APP_CLIENT_ID"):
        errors.append("the repository variable RELEASE_APP_CLIENT_ID is not set (docs/ci-security.md, Settings)")
    tags = remote_tags()
    errors += misplaced(plan, tags)
    for pkg_id, tag in plan.tags().items():
        try:
            if pkg_id in GO_MODULES:
                # The Go proxy remembers a miss, so it is not asked before the tag exists.
                check_versions(pkg_id, plan.version, root)
                continue
            check(tag, root)
            name, _ = registry.NAMES[pkg_id]
            if tag not in tags and registry.REGISTRIES[name](registry.NAMES[pkg_id][1], plan.version, None):
                errors.append(f"{pkg_id} {plan.version} is already on {name}, but tag {tag} does not exist")
        except (ReleaseError, registry.RegistryError) as error:
            errors.append(f"{pkg_id}: {error}")
    return errors


def preflight_warnings(plan: Plan) -> list[str]:
    """Return what Pietro should know before he approves."""
    warnings = [
        f"environment {name} still has a required reviewer: each package will wait for its own approval too"
        for name in ("release", "release-apis")
        if has_reviewer(name)
    ]
    for pkg_id in NPM:
        name = registry.NAMES[pkg_id][1]
        if pkg_id in plan.packages and not registry.npm_used_publisher(name):
            warnings.append(
                f"{name} was never published by a trusted publisher. Register it on npmjs.com now, before you approve; "
                "npm drops it after 2 days without a publish"
            )
    return warnings


def preflight(plan: Plan, root: Path) -> None:
    """Show the plan and stop when it cannot be released."""
    errors, warnings = preflight_errors(plan, root), preflight_warnings(plan)
    lines = [f"## Release {plan.version}", "", f"Commit `{plan.sha}`. Approving this publishes, for good:", ""]
    lines += [f"- `{tag}`" for tag in plan.tags().values()]
    lines += [f"- **Before you approve:** {text}." for text in warnings]
    lines += [f"- **Stopped:** {text}" for text in errors]
    summary(lines)
    for text in warnings:
        sys.stdout.write(f"::warning::{text}\n")
    if errors:
        raise TrainError("\n::error::".join(errors))


def push_tag(tag: str, sha: str) -> None:
    """Create one tag on GitHub. One push per tag: GitHub starts no run when more than three tags arrive at once."""
    login = base64.b64encode(f"x-access-token:{os.environ['APP_TOKEN']}".encode()).decode()
    # git reads the token from its environment, so it is never in a process's argv.
    auth = {
        "GIT_CONFIG_COUNT": "1",
        "GIT_CONFIG_KEY_0": "http.https://github.com/.extraheader",
        "GIT_CONFIG_VALUE_0": f"AUTHORIZATION: basic {login}",
    }
    command = ["git", "push", f"https://github.com/{REPO}.git", f"{sha}:refs/tags/{tag}"]
    done = subprocess.run(command, env={**os.environ, **auth}, capture_output=True, text=True, check=False)
    if done.returncode != 0:
        msg = f"could not create tag {tag}: {done.stderr.strip()}"
        raise TrainError(msg)
    sys.stdout.write(f"created {tag}\n")


def until(minutes: int, ready: Callable[[], bool]) -> bool:
    """Ask again and again until it is ready; say no when the time is over."""
    deadline = time.monotonic() + minutes * 60
    while not ready():
        if time.monotonic() > deadline:
            return False
        time.sleep(POLL_SECONDS)
    return True


def npm_publisher_ready(tag: str, sha: str) -> bool:
    """Say whether the tag's run proved the npm trusted publisher; raise when it cannot any more."""
    run = release_runs(sha).get(tag)
    if run is None:
        return False
    jobs = api(f"actions/runs/{run['id']}/jobs?per_page=100")["jobs"]
    result = next((job["conclusion"] for job in jobs if job["name"] == NPM_JOB), None)
    if result == "success":
        return True
    if result is not None or run["status"] == "completed":
        msg = (
            f"{tag}: the npm trusted publisher check did not pass, so no other tag was created. {run['html_url']} says "
            "what to register. Then re-run the failed jobs there, and after that the failed jobs here."
        )
        raise TrainError(msg)
    return False


def push(plan: Plan) -> None:
    """Create the tags. npm's go first and must prove their trusted publisher before the rest follows."""
    tags = remote_tags()
    if errors := misplaced(plan, tags):
        raise TrainError("\n::error::".join(errors))
    planned = plan.tags()
    npm = [tag for pkg_id, tag in planned.items() if pkg_id in NPM]
    others = [tag for pkg_id, tag in planned.items() if pkg_id not in NPM]
    for tag in npm:
        if tag not in tags:
            push_tag(tag, plan.sha)
    for tag in npm:
        if not until(NPM_MINUTES, lambda tag=tag: npm_publisher_ready(tag, plan.sha)):
            msg = f"{tag}: npm publisher check still open after {NPM_MINUTES} minutes; no other tag was created"
            raise TrainError(msg)
    for tag in others:
        if tag not in tags:
            push_tag(tag, plan.sha)
    waiting = {tag for pkg_id, tag in planned.items() if pkg_id not in GO_MODULES}

    def all_started() -> bool:
        waiting.difference_update(release_runs(plan.sha))
        return not waiting

    if not until(RUN_START_MINUTES, all_started):
        msg = f"these tags exist, but GitHub started no release run for them: {sorted(waiting)}"
        raise TrainError(msg)


@dataclass(frozen=True)
class Status:
    """Where one package's release stands."""

    missing: tuple[str, ...]
    run: str
    url: str

    @property
    def done(self) -> bool:
        """Released: every place shows it, and its run, if it has one, is green."""
        return not self.missing and self.run in ("success", "no run needed")

    @property
    def failed(self) -> bool:
        """Its run ended without success, so waiting longer changes nothing."""
        return self.run not in ("success", "no run needed", "running", "not started")


def status_of(pkg_id: str, plan: Plan, runs: dict[str, dict[str, Any]]) -> Status:
    """Ask GitHub and the registries about one package."""
    try:
        missing = tuple(registry.missing(pkg_id, plan.version))
    except registry.RegistryError as error:
        missing = (str(error),)
    if pkg_id in GO_MODULES:
        return Status(missing, "no run needed", "")
    run = runs.get(tag_of(pkg_id, plan.version))
    if run is None:
        return Status(missing, "not started", "")
    return Status(missing, run["conclusion"] if run["status"] == "completed" else "running", run["html_url"])


def install_matrix(ready: list[str]) -> list[dict[str, str]]:
    """List the install checks for the packages that are out."""
    checks = [
        {"check": language, "os": "ubuntu-24.04", "ids": " ".join(pkg_id for pkg_id in ids if pkg_id in ready)}
        for language, ids in LANGUAGES.items()
        if set(ids) & set(ready)
    ]
    if "rust-cli" in ready:
        checks += [{"check": "cli", "os": system, "ids": "rust-cli"} for system in CLI_SYSTEMS]
    return checks


def wait(plan: Plan) -> None:
    """Wait for every package, print the install checks to run, and stop when a package is not out."""
    statuses: dict[str, Status] = {}

    def settled() -> bool:
        runs = release_runs(plan.sha)
        for pkg_id in plan.packages:
            if pkg_id not in statuses or not (statuses[pkg_id].done or statuses[pkg_id].failed):
                statuses[pkg_id] = status_of(pkg_id, plan, runs)
        open_ids = [pkg_id for pkg_id, status in statuses.items() if not (status.done or status.failed)]
        sys.stderr.write(f"waiting for: {' '.join(open_ids) or 'nothing'}\n")
        return not open_ids

    until(WAIT_MINUTES, settled)
    ready = [pkg_id for pkg_id, status in statuses.items() if status.done]
    output("matrix", json.dumps(install_matrix(ready)))
    if late := [pkg_id for pkg_id in plan.packages if pkg_id not in ready]:
        msg = f"not released: {' '.join(late)}. The report says what to do for each."
        raise TrainError(msg)


def install_results(run_id: str) -> dict[str, str]:
    """Map each install check of this train run to its result."""
    jobs = api(f"actions/runs/{run_id}/jobs?per_page=100")["jobs"]
    found: dict[str, str] = {}
    for job in jobs:
        _, start, rest = job["name"].partition("Install check (")
        if start and "matrix." not in rest:
            found[rest.removesuffix(")")] = job["conclusion"] or "running"
    return found


def next_step(status: Status) -> str:
    """Say what to do about one package."""
    if status.done:
        return "nothing"
    if status.failed:
        return f"[re-run its failed jobs]({status.url}), then the failed jobs here"
    if status.run == "not started":
        return "re-run the failed jobs here"
    return "wait for its run and the registry, then re-run the failed jobs here"


def report(plan: Plan, run_id: str) -> None:
    """Write one line for every package and every install check, and fail unless all of them are good."""
    runs = release_runs(plan.sha)
    statuses = {pkg_id: status_of(pkg_id, plan, runs) for pkg_id in plan.packages}
    installs = install_results(run_id)
    lines = [
        f"## Release {plan.version}: result",
        "",
        "| Package | Public | Release run | Next step |",
        "|---|---|---|---|",
    ]
    for pkg_id, status in statuses.items():
        run = f"[{status.run}]({status.url})" if status.url else status.run
        public = "yes" if not status.missing else f"no: {', '.join(status.missing)}"
        lines.append(f"| {pkg_id} | {public} | {run} | {next_step(status)} |")
    lines += ["", "| Install check | Result |", "|---|---|"]
    lines += [f"| {name} | {result} |" for name, result in installs.items()] or ["| none ran | |"]
    lines += ["", "By hand, after this: the docs site and WinGet (docs/ci-security.md, After a release)."]
    summary(lines)
    expected = len(install_matrix(list(plan.packages)))
    good = sum(result == "success" for result in installs.values())
    if good != expected or not all(status.done for status in statuses.values()):
        msg = (
            f"the release is not complete: {good} of {expected} install checks passed; the summary lists every package"
        )
        raise TrainError(msg)


def approved(tag: str, sha: str, root: Path) -> bool:
    """Say whether Pietro approved the train that planned this tag, on this commit."""
    if not (root / PLAN).exists() or tag not in read_plan(root, sha).tags().values():
        return False
    runs = api(f"actions/workflows/{Path(TRAIN).name}/runs?event=push&branch=main&head_sha={sha}&per_page=100")
    reviews = [
        review
        for run in runs["workflow_runs"]
        if run["path"].split("@")[0] == TRAIN and run["head_repository"]["full_name"] == REPO
        for review in api(f"actions/runs/{run['id']}/approvals")["items"]
    ]
    return any(
        review["state"] == "approved" and TRAIN_ENVIRONMENT in [item["name"] for item in review["environments"]]
        for review in reviews
    )


def gate(tag: str, sha: str, root: Path) -> str:
    """Return the environment that approves this tag's run. Every run passes one with a person behind it."""
    if approved(tag, sha, root):
        return "release"
    for environment in ("release-manual", "release"):
        if has_reviewer(environment):
            return environment
    msg = "no train approval covers this tag, and neither release-manual nor release has a required reviewer"
    raise TrainError(msg)


def append(variable: str, text: str) -> None:
    """Append to the file GitHub names in the variable, and show the text in the log."""
    sys.stdout.write(text)
    if path := os.environ.get(variable):
        with Path(path).open("a", encoding="utf-8") as file:
            file.write(text)


def summary(lines: list[str]) -> None:
    """Write the run's summary page."""
    append("GITHUB_STEP_SUMMARY", "\n".join(lines) + "\n")


def output(name: str, value: str) -> None:
    """Set a step output."""
    append("GITHUB_OUTPUT", f"{name}={value}\n")


def main(argv: list[str]) -> int:
    """Run one step and return its exit status."""
    root, sha = Path(), os.environ["GITHUB_SHA"]
    try:
        match argv:
            case ["gate", tag]:
                output("environment", gate(tag, sha, root))
            case ["preflight"]:
                preflight(read_plan(root, sha), root)
            case ["push"]:
                push(read_plan(root, sha))
            case ["wait"]:
                wait(read_plan(root, sha))
            case ["report"]:
                report(read_plan(root, sha), os.environ["GITHUB_RUN_ID"])
            case _:
                sys.stderr.write(f"{__doc__}\n")
                return 2
    except (ReleaseError, registry.RegistryError) as error:
        sys.stdout.write(f"::error::{error}\n")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
