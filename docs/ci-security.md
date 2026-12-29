# CI security model

The repo is public and will use self-hosted runners. The rule: **code from a pull request never runs on a self-hosted runner and never sees a secret.** This page says how that is enforced, what is already set, and what Pietro must set up on the runner host.

## 1. Who runs where

| Event | Runner | Token | Secrets |
|---|---|---|---|
| `pull_request` from a fork | GitHub-hosted only | read-only (`contents: read`) | none |
| `pull_request` from a branch in this repo | GitHub-hosted only | read-only | none |
| `push` to `main` | self-hosted when `vars.TRUSTED_RUNNER_LABEL` is set, else GitHub-hosted | `contents: read` | none |
| `schedule`, `workflow_dispatch` on `main` (mutation) | self-hosted when the label is set | `contents: read` | none |
| mutation issue job (`mutation.yml`, `issue`, main only, after the ratchet) | GitHub-hosted (`ubuntu-latest`) | `contents: read`; only this job adds `issues: write` | none |
| `pull_request` touching the flake or the Rust code (`nix.yml`) | GitHub-hosted only (Linux, macOS) | read-only | none |
| `pull_request` touching the CLI build (`cli-build.yml`) | GitHub-hosted only (Linux, macOS, Windows) | read-only | none |
| `workflow_dispatch` on another branch (mutation) | GitHub-hosted only | `contents: read`; a `full` run reports the scores, but no issue job and no baseline change | none |
| release train (`release-train.yml`, `push` to `main` that changes `release/plan.json`) | GitHub-hosted only | read-only; the tags job adds `id-token: write` | none stored; the tags job gets a one-hour GitHub App token in `release-train`, after a required review |
| release (`release.yml`, tags `<id>-v<version>`) | GitHub-hosted only | widened per job | only in the `release` or `release-apis` environment, after the train's review or one in `release-manual` |
| `pull_request` touching the install check (`install-check.yml`) | GitHub-hosted only (Linux, macOS, Windows) | read-only | none |

Same-repo pull requests stay on GitHub-hosted runners on purpose. The runner group can only allow or deny by workflow ref, and a fork pull request and a same-repo pull request share the same ref shape (`refs/pull/N/merge`). Allowing one would allow the other. Members lose nothing: the same checks run on GitHub-hosted runners.

No workflow uses `pull_request_target` or `workflow_run`. zizmor fails CI if one is added in a dangerous way.

## 2. The layers

A fork can edit any workflow file in its pull request, so no single line in a workflow is a guarantee. The layers below are independent; each one alone stops a fork from reaching a self-hosted runner.

1. **Runner group restriction (the real wall, set on the runner side).** The self-hosted runners live in a runner group that allows only this repo and only named workflows on `refs/heads/main`: `brasil-interface/brasil-interface/.github/workflows/ci.yml@refs/heads/main` and `.../mutation.yml@refs/heads/main`. The release jobs never run there. A pull request runs its workflow from `refs/pull/N/merge`, which the group rejects, whatever `runs-on` says.
2. **Approval for outside contributors (repo setting).** Actions runs from every outside contributor wait for a maintainer to approve them (`fork-pr-contributor-approval: all_external_contributors`). Read the workflow diff before approving.
3. **Job-level runner choice.** Every job picks `vars.TRUSTED_RUNNER_LABEL` only for `push` to `main` (or scheduled and manual runs on `main`), and `ubuntu-latest` otherwise. Until the variable is set, everything runs on GitHub-hosted runners.
4. **Guard step.** The first step of every job that may run self-hosted fails when `runner.environment == 'self-hosted'` and the event is not trusted. It catches a misconfigured runner group.
5. **Least privilege.** Every workflow starts with `permissions: contents: read`; a job widens only what it needs (`security-events: write` for CodeQL upload, `issues: write` for the mutation issue job, main only). Checkout uses `persist-credentials: false`.
6. **No secrets in pull request workflows.** None of `ci.yml`, `codeql.yml`, `spec.yml` reads a secret. Fork pull requests get no secrets from GitHub anyway; the rule keeps same-repo pull requests the same.
7. **Release credentials behind a reviewer.** Only the publish jobs of `release.yml` hold a publishing credential, and only in the `release` or `release-apis` environment, after Pietro approves the train or the single tag. Every registry but Maven Central and the PHP mirror uses OIDC trusted publishing, so there is no long-lived secret for it at all. Section 6 has the details.

Every package is open for release since the 1.0.0 pull request: its id is in `release/allowed.json` and its manifest no longer refuses to publish. To close one, take its id out of `release/allowed.json`; the tag run then stops at the guard. To also block a publish by hand, put back the manifest line that `PACKAGES` in `scripts/release_guard.py` names. Packagist reads the public mirrors, and a Go version tag is the release: neither has a manifest guard.

## 3. Supply chain

- Every action is pinned to a full commit SHA with the version in a comment. Renovate (`.github/renovate.json`, `config:best-practices`) opens grouped weekly PRs that update the SHAs, the lockfiles and the Nix flake, after a 3-day minimum release age.
- `make workflows` runs actionlint and zizmor (offline, all severities) on every workflow in CI.
- `make deps-audit` runs OSV-Scanner over every lockfile in CI.
- `make secrets` runs gitleaks over the branch's commits in CI; `.githooks/pre-commit` runs it on staged files locally and refuses to commit without it.
- CodeQL (`codeql.yml`) scans every supported language in the tree with `security-extended`, on pull requests, on `main` and weekly. It skips the saved pages in `spec/evidence/*.html` (`.github/codeql/codeql-config.yml`): third-party sources, not our code.
- harden-runner runs first in every job with `egress-policy: audit`. After two weeks of clean runs, read the StepSecurity insights for each job, write the allowed endpoints into `allowed-endpoints`, and switch to `egress-policy: block`.

## 4. What Pietro sets up on the runner host

Goal: every job gets a fresh machine that exists for that one job and is destroyed after it (ephemeral, just-in-time). A job must never see files, caches or processes from an earlier job.

### Option A (recommended): actions-runner-controller on a small Kubernetes

1. Install k3s (or any Kubernetes) on the host, plus the ARC controller (`gha-runner-scale-set-controller` Helm chart).
2. Create a GitHub App owned by Pietro with only **Self-hosted runners: read and write** on this repo. Store its key in a Kubernetes secret, never in the repo.
3. Install one runner scale set (`gha-runner-scale-set` chart) named after the label you will put in `TRUSTED_RUNNER_LABEL`, e.g. `brasil-interface-trusted`, with `minRunners: 0`, `maxRunners: 4`, container mode `dind` off, and a pod template that runs as non-root with no host mounts. Each job gets a new pod; ARC registers it just in time and deletes it after one job.
4. For egress control on ARC, install StepSecurity's ARC harden-runner daemonset (audit mode first), or a Kubernetes `NetworkPolicy` that allows only the endpoints from section 3.

### Option B: one VM per job

1. Use a hypervisor that boots a VM from a clean image in seconds (Incus, Firecracker, Proxmox linked clones).
2. A small supervisor loop asks GitHub for a just-in-time runner config (`POST /repos/brasil-interface/brasil-interface/actions/runners/generate-jitconfig` with the runner group id and the label), boots a fresh VM, starts `./run.sh --jitconfig <config>` inside it, and destroys the VM when the runner exits. A JIT runner takes exactly one job.
3. Give the VMs no route to the host's LAN, and an egress proxy that logs (audit) and later allows only the listed endpoints.

### Either way

- **Runner group:** Settings > Actions > Runner groups (org) or the repo's runner settings: a group with **only this repository**, **Allow public repositories** on (needed for a public repo), and **Selected workflows** set to the `@refs/heads/main` entries listed in section 2.
- **Label:** set the repo variable `TRUSTED_RUNNER_LABEL` to the scale set or label name. Unset it to send everything back to GitHub-hosted runners at once.
- **No secrets on the host** beyond the GitHub App key the controller needs. Nothing in a job should read host files.
- **Nix cache:** keep using `cache-nix-action` (GitHub's cache) rather than a host-shared `/nix/store`, so jobs stay isolated.
- **Updates:** ARC and the runner image update through Renovate-style PRs or a monthly manual bump; JIT runners refuse to start when too old, which is a feature.

## 5. Repo settings (applied with `gh`)

The exact changes and their date are recorded in the PR that introduced this file. In short:

- Branch protection on `main`: required status check **CI ok** (strict, up to date), 1 approving review, code owner review, dismiss stale reviews, last-push approval, signed commits, linear history, conversation resolution, **force pushes and deletions blocked**, **admins included**.
- Actions: approval required for runs from all outside contributors; default workflow token read-only; Actions cannot approve pull requests.
- Code scanning: default setup off (replaced by `codeql.yml`).
- Secret scanning push protection on; Dependabot alerts on (Renovate reads them; no Dependabot PRs).
- Environments `release-train` and `release-manual` with Pietro as required reviewer; `release` and `release-apis` take deployments from release tags only. Section 6 lists what the release needs on top.

Still to do by Pietro (needs his account): install the Renovate GitHub App on this repo, set up the runner host above, set `TRUSTED_RUNNER_LABEL`.

## 6. Releases

### How a release runs

Two actions from Pietro: merge the version pull request, then approve once.

1. **Version pull request.** `nix develop .#repo -c make release-pr VERSION=1.1.0 NOTES="Refresh the CEST table."` makes a branch from `origin/main`, sets the version everywhere, writes `release/plan.json` and opens the pull request with his `gh` login. The places are in `MANIFEST_VERSIONS` and `GO_VERSIONS` in `scripts/release_guard.py`: manifests, sibling pins, lockfiles, the `apis` User-Agent and its test, and the Dart changelogs, which get NOTES as the new entry. The CLI install pages of the docs move too. `SPEC_VERSION` is the version of the spec, not of the package (C-VER-1), and never moves here. All packages move together unless `ONLY="ruby ruby-apis"` names some; the three crates share one version, and so do the two Java packages, so each group moves whole.
2. **Merge it.** The change to `release/plan.json` starts `release-train.yml`. Its preflight checks the settings, the versions, the tags and the registries, changes nothing, and writes what it will publish and any warning to the run's summary.
3. **Approve** the `release-train` deployment in that run. The tags job then creates one tag per package on the merge commit. npm's two go first, and no other tag is created until npm accepts their trusted publisher. Go needs only its tag. Each other tag starts its own `release.yml` run, which sees the approval and asks for no second one.
4. **Read the report.** The train waits for the registries, installs every package from them with one real call per language and the CLI on Linux, macOS and Windows, and ends with one line per package. It is green only when everything is.

Versions are plain `X.Y.Z`: no pre-release, no build part, no leading zero. A new package also adds its id to `release/allowed.json`, its places to `release_guard.py`, its name to `release_registry.py` and a check to `install_check.sh`.

**When a step fails**, "Re-run failed jobs" is always safe. A tag already on this commit stays; one on another commit stops the train before it creates any. A publish job skips a version that is out with the same files and stops on other files. The report names the run to re-run for each package; after that, re-run the failed jobs of the train, which waits and checks again. Only a re-run of the tags job asks for approval again.

- **No Mac runner:** only `rust-cli` waits for it, and nothing of the CLI is published before all its builds are attested. The other packages go out. GitHub may cancel a job that waits too long for a runner; re-run the failed jobs of the `rust-cli-v<version>` run. GitHub allows that for 30 days, and the build files are kept as long. The train itself waits 5.5 hours, then fails and lists what is late.
- **npm publisher missing:** register it (table below), re-run the failed jobs of the `ts` or `ts-apis` run, then those of the train.
- **A mismatch, or a bug in the tagged commit:** that version is spent for that package. Fix it and release a new version.

**By hand, the backup.** Bump the version in a pull request (`python3 -E -s scripts/release_bump.py`, or edit the files), and after the merge tag the commit yourself: `git tag <id>-v<version> <sha> && git push origin <id>-v<version>`, one push per tag, because GitHub starts nothing when more than three tags arrive at once. If the pull request contains `release/plan.json`, reject the train's approval first. Each tag's run waits for its own approval in `release-manual`. **Go is the exception:** it has no run, so pushing its tag by hand is the release, with no approval after it. The ids are the keys of `PACKAGES`; Go tags are `packages/go/brasilinterface/v<version>` and `packages/go/brasilinterface-apis/v<version>`. Tags can go in any order, because `release.yml` waits where the order matters. `gh workflow run install-check.yml -f version=<version>` runs the install checks.

The jobs of `release.yml`:

| Job | Runs | Token | Credential | Package code it runs |
|---|---|---|---|---|
| guard | `scripts/release_guard.py` on the tag, then finds the environment that must approve it | `contents: read`, `actions: read` | none | none |
| approve | waits in that environment: `release` when Pietro approved the train that planned this tag on this commit, else `release-manual` | none | none | none |
| order | waits until the package this one builds on is public | `contents: read` | none | none |
| build | the package build, with the toolchain from `flake.lock` (`nix develop .#<unit>`) | `contents: read` | none, no environment, no OIDC | yes: dependencies, build scripts |
| attest | a build provenance attestation for the build's files (not for pub.dev or the PHP mirror) | `contents: read`, `id-token`, `attestations: write` | Sigstore only | none |
| npm-publisher | trades its OIDC token at npm, as `npm publish` does, and stops with what to register when npm refuses. npm does not say there whether `npm publish` itself is allowed | `contents: read`, `id-token` | OIDC, in `release` | none |
| cli (`rust-cli` only, `cli-build.yml`) | builds `brasili` for five targets, the `.deb`, `.rpm`, `SHA256SUMS`, npm packages, Homebrew formula and WinGet manifests, then installs them from localhost on Linux, macOS and Windows | `contents: read` | none, no environment, no OIDC | yes |
| attest-cli | an attestation for every file `cli` made | as attest | Sigstore only | none |
| publish-&lt;registry&gt; | waits for attest where there is one, then uploads | `contents: read`, plus `id-token` where the registry uses OIDC | that one registry's, in `release` (PyPI apis: `release-apis`) | none |

The build job hands the files over as an artifact. `actions/download-artifact` (v8.0.2) checks each download against the digest recorded at upload and fails the job on a mismatch (`digest-mismatch` defaults to `error`). A publish job never runs a package's build script. Its tools are pinned: by `flake.lock` (`nix develop .#<unit>`), by commit SHA (actions), or by exact version where neither applies: Dart 3.14.3 through `setup-dart` for pub.dev, Hex 2.8.0 through `mix local.hex`. pub.dev and the PHP mirror have no build artifact and no attestation: pub.dev packs the tagged source itself, and the PHP job pushes a git tree. Three registry tools pack from source and cannot upload a prebuilt file, so those publish jobs pack the tagged checkout again: `cargo publish --no-verify` (no compile, no build script) and `mix hex.publish package` with `MIX_ENV=prod`, after `mix deps.get --only prod --check-locked` downloads the locked dependencies, which Hex requires (it evaluates our `mix.exs`, compiles nothing and runs no dependency code). Both first compare their pack with the build's file. `dart pub publish` packs and resolves the tagged source; pub runs no package code on resolve or publish. The PHP job runs only git.

`rust-cli` also ships prebuilt binaries. After attest-cli, three jobs in `release` ship them: publish-github creates the GitHub release (`contents: write`, the only job that widens `contents`) with the archives, packages, `SHA256SUMS`, install scripts and the attestation bundle; publish-npm-cli publishes `@brasil-interface/brasili-<os>-<cpu>` and then the wrapper `@brasil-interface/brasili` (OIDC); publish-homebrew, after the GitHub release, pushes `Formula/brasili.rb` to `brasil-interface/homebrew-tap` with the deploy key `HOMEBREW_TAP_DEPLOY_KEY`, over ssh that trusts only GitHub's published host key. publish-github makes the release as a draft, checks its files by name and SHA-256, and only then publishes it. A rerun replaces a leftover draft. A published release is never changed: publish-github ends green only if it already holds exactly this run's files (same names, same SHA-256), and fails otherwise. publish-npm-cli skips a version only when npm's `dist.integrity` equals this run's tarball, and fails otherwise. publish-homebrew never replaces the formula with an older version. "Re-run all jobs" rebuilds different bytes, so it fails there and changes nothing; "Re-run failed jobs" reuses the run's files. `cli-build.yml` also runs alone on a pull request that touches it, as a dry run with nothing published. `release.yml` calls it with `./`, so the file runs from the tagged commit; zizmor's `self-repository` rule is ignored on that one line because actionlint rejects the `$/` form it suggests.

WinGet takes a manual pull request. After the GitHub release: fork `microsoft/winget-pkgs`, copy the `winget/manifests/` folder from the run's `cli-dist` artifact (or run `python3 -I scripts/cli_dist.py --version <v> --dist <folder with the release's SHA256SUMS and archives> --out out`) into the fork's root, check it with `winget validate --manifest <folder>` on Windows, and open the pull request. The first one gets a human review, so allow days.

Go has no job here: the tag is the release. Its tags do not match `*-v*`, so no workflow runs. The module paths fit v0 and v1; a v2 needs `/v2` at the end of the path. Once proxy.golang.org has served a version, it keeps it even if the tag is moved or deleted.

Order matters in two places, and the order job of `release.yml` keeps it. Rust: `rust-core`, then `rust-apis`, then `rust-cli`, each after the previous is on crates.io. Maven: `java` ships the parent pom and `core` in one Central deployment, so `java-apis` waits until `java` is on Maven Central. The `brasili` crate also waits for attest-cli, so it never goes out without its binaries.

### After a release

- **WinGet** stays a pull request by hand, because Microsoft reviews it. The manifests are ready in the `cli-dist` artifact (30 days) or can be made again at any time from the public release; the paragraph above has the command. Automating it needs a personal token that can push to a fork of `microsoft/winget-pkgs`, a long-lived secret for a step that waits for a human anyway.
- **Docs site.** It is on Cloudflare Pages by direct upload, by hand. Proposed, not built: a last job in `release-train.yml`, after the install checks, that builds `docs/` without a credential, hands the files over as an artifact, and uploads them with `wrangler pages deploy` from a second job in a new environment `docs-site` (only `main`, no reviewer, since it holds nothing but the site). It needs one new secret there, a Cloudflare API token with the single permission Account > Cloudflare Pages > Edit. Cloudflare cannot limit that token to one Pages project, so it could change every Pages site in the account: that is the cost to weigh.

### The first release of a package

The first release is manual for npm (`@brasil-interface/core`, `@brasil-interface/apis`), crates.io, pub.dev and Hex: trusted publishing there needs the package to exist. Publish that one version by hand from the same commit and do not push its tag, or the tag run fails at upload because the version exists. Push the tag only from the second version on. PyPI and RubyGems took their first release from the tag, through pending publishers that 1.0.0 has used; a new package there needs its own. NuGet trusted publishing works from the first version.

The CLI's six npm packages cannot work that way: without the `rust-cli-v1.0.0` tag, 1.0.0 gets no GitHub release, no formula and no install-script target. So they start at a placeholder version, which creates them without blocking the tag:

1. Logged in to npm as an owner of the `brasil-interface` org, publish `0.0.0-bootstrap.0` of each under the dist-tag `bootstrap` and deprecate it:

   ```sh
   d=$(mktemp -d)
   for p in brasili brasili-linux-x64 brasili-linux-arm64 brasili-darwin-arm64 brasili-darwin-x64 brasili-win32-x64; do
     mkdir "$d/$p"
     printf '{"name":"@brasil-interface/%s","version":"0.0.0-bootstrap.0","description":"Placeholder; install 1.0.0 or later.","license":"MIT","repository":{"type":"git","url":"git+https://github.com/brasil-interface/brasil-interface.git"}}\n' "$p" > "$d/$p/package.json"
     npm publish "$d/$p" --tag bootstrap --access public
     npm deprecate "@brasil-interface/$p@0.0.0-bootstrap.0" "Placeholder; install 1.0.0 or later."
   done
   rm -rf "$d"
   ```

2. On npmjs.com, add a trusted publisher to each of the six: GitHub Actions, owner `brasil-interface`, repository `brasil-interface`, workflow `release.yml`, environment `release`. Under allowed actions, also allow `npm publish`: a new one allows only `npm stage publish`, and the job runs `npm publish`. Do this just before step 3: npm drops a trusted publisher that has not published within 2 days.
3. Push `rust-cli-v1.0.0`. Its npm publish takes the `latest` dist-tag, which may point at the placeholder until then. Afterwards, `npm dist-tag rm @brasil-interface/<p> bootstrap` for each.

What stays visible forever: the deprecated `0.0.0-bootstrap.0` in each package's version list. Unpublishing it is not an option, because it would delete a package whose only version it is, trusted publisher included.

The `brasili` crate shares the `rust-cli-v1.0.0` tag, so it started at a placeholder too (table below).

Whether the same placeholder fits the other first manual releases (steps unchanged here):

| Registry | Fits | What stays visible forever |
|---|---|---|
| npm (`core`, `apis`) | yes, the same commands with those names | the deprecated `0.0.0-bootstrap.0` in the version list |
| crates.io (`brasil_interface`, `brasil_interface_apis`, `brasili`) | yes: a stub crate with the real name at `0.0.0-bootstrap.0`, then `cargo yank` | the yanked version and its page; crates.io never deletes a version |
| pub.dev | yes: a pre-release placeholder, which pub.dev does not show as the current version, retracted within its 7-day window | the retracted version; pub.dev deletes nothing |
| Hex | yes: `0.0.0-bootstrap.0`, then `mix hex.retire` | the retired version; reverting it would delete a package whose only version it is |

### Who can start one

Only Pietro, in one of two ways:

- **The train.** The tags job is the only one that can act as the release GitHub App. The App's workload federation policy trusts one combination: this repository, `release-train.yml` on `main`, a `push`, and the environment `release-train` (by its node id, in the claim `environment_node_id`), whose reviewer is Pietro. There is no private key to steal. The App may write contents, on this repository only. It is not an admin, so the protection of `main` holds for it, and the ruleset lets it create release tags but not move or delete them.
- **By hand.** The ruleset lets only the admin role create the tag, and the run then waits in `release-manual`. A Go tag has no run: pushing it is the release, as it was before.

`release` and `release-apis` have no reviewer of their own, or a release would need about 20 approvals. What still protects them: only a run on a release tag can enter them, and only the App (after the approval) and an admin can create such a tag.

What this gives up: the workflow, scripts and allowlist that run are the ones in the tagged commit, so the guard and `release-manual` are **a safety catch against mistakes, not protection from someone who can create a release tag**. Someone with Pietro's admin login could tag a commit whose `release.yml` skips `release-manual`, and publish without an approval. Before, that needed a second step, an approval; but the same login could give that too. Protect the login: it was the real wall before and still is.

One approval for everything also means it comes before the packages are built. What Pietro approves is the commit; the attestation then ties each file to that commit and run. The build still runs dependencies' code, with no credential, as it did before.

| Way to create the tags | Why not, or why |
|---|---|
| `GITHUB_TOKEN` | a tag it pushes starts no workflow, and letting it past the ruleset would let every workflow with `contents: write` past |
| Deploy key with write access | GitHub gives it an admin's git rights, so it could also push to `main`; the ruleset can only name all deploy keys at once; a long-lived secret |
| Personal access token | acts as Pietro everywhere the token reaches; a long-lived secret |
| Every package as a job of one run, on one tag | pub.dev accepts only a push of its own tag, and Go needs its tags, so a tag credential is needed anyway |
| **GitHub App with workload federation** | chosen: contents only, one repository, one approved job, no stored key. In public preview at GitHub; if it goes away, add a private key as a secret of `release-train`, or tag by hand |

### Settings the release needs

For the release train, **to do by Pietro, in this order**. Until they are done the train stops at its preflight and releases by hand work as before.

1. **Release App** (creates the tags without a stored key). Organization `brasil-interface` > Settings > Developer settings > GitHub Apps > New GitHub App: name `brasil-interface-release`, homepage the repository, webhook off, repository permission **Contents: read and write** and nothing else, "Only on this account". Generate no private key. Install it on `brasil-interface/brasil-interface` only.
2. **Its policy** (ties it to the approval). The App > Credentials > Workload federation > New policy: repository `brasil-interface/brasil-interface`, workflow `.github/workflows/release-train.yml`, branch `main`, selected events: `push`, and the extra claim `environment_node_id` = the node id of the environment `release-train`, from `gh api repos/brasil-interface/brasil-interface/environments/release-train --jq .node_id`. GitHub's form refuses the claim `environment`. Without this claim the approval protects nothing. If the environment is deleted and created again, its id changes, and this policy must be updated.
3. **Variable, environments and rulesets**, with an admin `gh` login. `APP_ID` and `CLIENT_ID` are on the App's page.

   ```sh
   R=repos/brasil-interface/brasil-interface ME=$(gh api user --jq .id)
   gh variable set RELEASE_APP_CLIENT_ID --repo brasil-interface/brasil-interface --body "$CLIENT_ID"
   # release-train: only main, Pietro approves. release-manual: only release tags, Pietro approves. No admin bypass.
   for e in release-train:main:branch 'release-manual:*-v*:tag'; do
     IFS=: read -r name pattern type <<< "$e"
     jq -n --argjson me "$ME" '{can_admins_bypass: false, prevent_self_review: false, reviewers: [{type: "User", id: $me}],
       deployment_branch_policy: {protected_branches: false, custom_branch_policies: true}}' |
       gh api -X PUT "$R/environments/$name" --input -
     gh api "$R/environments/$name/deployment-branch-policies" -f name="$pattern" -f type="$type"
   done
   # A second ruleset without the App: it may create release tags, never move or delete one.
   gh api "$R/rulesets/30238924" | jq '{name: "Release tags: final", target, enforcement, conditions, bypass_actors,
     rules: [{type: "update"}, {type: "deletion"}, {type: "non_fast_forward"}]}' | gh api -X POST "$R/rulesets" --input -
   # Go on only if this prints "Release tags: final active". Then let the App past the first one.
   gh api "$R/rulesets" --jq '.[] | select(.name == "Release tags: final") | "\(.name) \(.enforcement)"'
   gh api "$R/rulesets/30238924" | jq --argjson app "$APP_ID" '{name, target, enforcement, conditions, rules,
     bypass_actors: (.bypass_actors + [{actor_id: $app, actor_type: "Integration", bypass_mode: "always"}])}' |
     gh api -X PUT "$R/rulesets/30238924" --input -
   ```

4. **Last, and only after this change is on `main`:** Settings > Environments > `release`, then `release-apis`: untick **Required reviewers** and save. Keep their tag rules. Done earlier, a tag would publish with no approval, because the old `release.yml` has no approve job.
5. **On the day of the second version of npm `core` and `apis`**, after the preflight and before the approval: add their trusted publishers (table below), with `npm publish` allowed.

To go back: tick Required reviewers again on `release` and `release-apis`, and remove the App from the ruleset.

In place (checked through the API on 2026-12-22):

- **Tag ruleset "Release tags: owner only"**, active, target tags, include `refs/tags/*-v*`, `refs/tags/v*` and `refs/tags/packages/go/**` (Go releases). Rules: creation, update, deletion, non-fast-forward. Bypass: the repository admin role only.
- **Environment `release-apis`**: required reviewer Pietro (until step 4), admin bypass off, the single tag rule `python-apis-v*`, no branch rule, no secrets.
- **Environment `release`**: required reviewer Pietro (until step 4), tag rule `*-v*` with no branch rule, admin bypass off (checked with `gh api` on 2026-12-24).
- **Collaborators**: only Pietro (admin).
- **Trusted publishers on PyPI, RubyGems and NuGet**: re-registered by Pietro under owner `brasil-interface`, as he reported (the registries have no API to check this from here).

In place (names checked through the API on 2026-12-27; values cannot be read back):

- **Environment `release` secrets**: `GPG_PRIVATE_KEY`, `MAVEN_GPG_PASSPHRASE`, `MAVEN_CENTRAL_USERNAME`, `MAVEN_CENTRAL_PASSWORD` (Central Portal user token).
- **Deploy keys, as `release` environment secrets**: `HOMEBREW_TAP_DEPLOY_KEY` (write on `brasil-interface/homebrew-tap`, read by publish-homebrew), `PHP_MIRROR_DEPLOY_KEY` (write on `brasil-interface/php`) and `PHP_APIS_MIRROR_DEPLOY_KEY` (write on `brasil-interface/php-apis`), both read by publish-packagist. Each key reaches one repository, belongs to no person and does not expire. The jobs pin GitHub's ed25519 host key from `api.github.com/meta`; if GitHub rotates it, update the two `known_hosts` lines in `release.yml`. To replace a key without printing it, then delete the old one from the repository's deploy keys:

  ```sh
  add_key() {  # <repository> <secret name>
    d=$(mktemp -d)
    ssh-keygen -q -t ed25519 -N '' -C release.yml -f "$d/key"
    gh repo deploy-key add "$d/key.pub" --repo "brasil-interface/$1" --allow-write --title "release.yml in brasil-interface/brasil-interface"
    gh secret set "$2" --repo brasil-interface/brasil-interface --env release < "$d/key"
    rm -rf "$d"
  }
  add_key homebrew-tap HOMEBREW_TAP_DEPLOY_KEY
  add_key php PHP_MIRROR_DEPLOY_KEY
  add_key php-apis PHP_APIS_MIRROR_DEPLOY_KEY
  ```
- **Repository variable**: `NUGET_USER` (the nuget.org account of the trusted publishing policy). `RUBYGEMS_OWNER_ID` was deleted on 2026-12-28, since both gems are out. Only the first push of a new gem through a pending publisher needs it again: set it to the RubyGems account ID from the pending publishers page, and delete it after.
- **Organization `brasil-interface`, Settings > Actions > General**: only GitHub's own actions and `step-security/harden-runner`, `cachix/install-nix-action`, `nix-community/cache-nix-action`, `pypa/gh-action-pypi-publish`, `rust-lang/crates-io-auth-action`, `rubygems/configure-rubygems-credentials`, `NuGet/login` and `dart-lang/setup-dart` may run. That covers every action the workflows pin; a new one needs an entry first. Keep the organization's default workflow token read-only, so `permissions:` in each job stays the only widening.

Still to do:

- **Trusted publishers of npm `core` and `apis`** (step 5 above), added on 2026-12-28. They stay only if a release publishes both before 2026-12-30 10:36 UTC, since npm drops a trusted publisher that has not published within 2 days. Otherwise add them again with step 5. The train changes nothing for any registry: the workflow stays `release.yml` and the environments stay `release` and `release-apis`. Every trusted publisher names repository owner `brasil-interface`, repository `brasil-interface`, workflow `release.yml` and an environment. Without the environment, any workflow named `release.yml` on any branch gets a token the registry accepts. A publisher registered before the move to the organization names `pietrobondioli` and no longer matches: GitHub's OIDC token carries the new owner and its IDs. For npm `core` and `apis`, register them just before their second version: the 2-day limit and the `npm publish` permission above apply to them too.

| Registry | Package | Environment | Also |
|---|---|---|---|
| npm | `@brasil-interface/core`, `@brasil-interface/apis` | `release` | |
| npm | `@brasil-interface/brasili` and `@brasil-interface/brasili-{linux-x64,linux-arm64,darwin-arm64,darwin-x64,win32-x64}` | `release` | publisher workflow `release.yml` for all six |
| PyPI | `brasil-interface` | `release` | pending publisher, used by 1.0.0 |
| PyPI | `brasil-interface-apis` | `release-apis` | pending publisher, used by 1.0.0 |
| crates.io | `brasil_interface`, `brasil_interface_apis`, `brasili` | `release` | |
| RubyGems | `brasil_interface`, `brasil_interface-apis` | `release` | pending publisher, used by 1.0.0 |
| NuGet | `BrasilInterface`, `BrasilInterface.Apis` | `release` | policy owner is `NUGET_USER` |
| pub.dev | `brasil_interface`, `brasil_interface_apis` | `release` | tag patterns `dart-v{{version}}` and `dart-apis-v{{version}}` |
| Hex | `brasil_interface`, `brasil_interface_apis` | `release` | workload identity, after the first manual release; no `HEX_API_KEY` |

Maven Central has no trusted publishing: it uses the user token and GPG key in `release`, and only the Maven publish job reads them. Packagist reads the mirrors `brasil-interface/php` and `brasil-interface/php-apis`, registered there as `brasil-interface/core` and `brasil-interface/apis`. Both mirrors hold 1.0.0, and Packagist updates itself when a mirror gets a new tag. A rerun of publish-packagist ends green only when the mirror's `v<version>` tag already holds this run's tree; otherwise it fails, since Packagist versions are final.
