# brasil-interface: agent guide

What an agent cannot learn from the code. Keep it a map: rules that grow move into lints or templates.

## Fast path

| Want | Use | Not |
|---|---|---|
| A toolchain | `nix develop .#<unit>` (`ts`, `rust`, `lean`, `python`, `java`, `php`, `csharp`, `go`, `ruby`, `dart`, `elixir`, `docs`, `tools`, `sql`, `repo`) | Global installs |
| Run a unit's gates | `nix develop .#<unit> -c make ci UNIT=<unit>` | Calling the linters by hand |
| Repo-wide gates (spec, Python lint, architecture, commit lint, secrets, workflows, dependency audit, drift) | `nix develop .#repo -c make repo-check` | Calling the tools by hand |
| Before a push to a pull request | `make pre-push` (see Order of checks); a push that only saves WIP may skip it | The full set locally; `make full` is for runs by hand |
| Git hooks (gitleaks, commit message) | `make setup-hooks` | Committing without them |
| Regenerate stubs, registries, cases, docs data | `make generate` | Editing generated files |
| See what a change touches | `make plan` | Guessing |
| Quick type check while editing (not the gate) | `nix develop .#python -c make ty UNIT=python` | Waiting for `make lint` (pyright is the gate) |
| Release | `nix develop .#repo -c make release-pr VERSION=x.y.z NOTES="..."`, then Pietro merges and approves once (`docs/ci-security.md`, section 6) | Tags or version edits by hand |
| Rules for a function | `spec/domains/<d>/rules.pt-br.md` (normative), `spec/conventions/conventions.md`, `spec/decisions/` | Other libraries, v1 code |
| Add an area (domain) | `docs/adding-an-area.md`: files to create, the 5 one-line lists, DEC numbers | Editing a shared or generated list |

## Order of checks

Small and early first, heavy work once. This is one attempt at a better workflow; it will change with what we measure.

1. Each edit: `make test-one UNIT=<u> ONLY=<runner args>`, the tests of the function you changed, in one language. ONLY goes to the language's own runner: `ONLY=./cpf/` for go, `ONLY=CpfTest` for java, `ONLY=cpf` for ts or rust. It fails when no test ran.
2. It works: `make cases UNIT=<u> DOMAIN=<d>`, that domain's shared cases, same language.
3. Then the other languages, same two steps. Never start all ten before one passes, so a wrong rule fails once.
4. Before a push to a pull request: `make pre-push`, the repo checks then fmt and lint of the units changed since the branch's last push (since main's fork point for a new branch); it stops at the first failure. GitHub still runs the full set on every push to a pull request, so a lint error a local run skipped still shows there.
   - A push that only saves unfinished work, on a branch with no pull request yet, may skip `make pre-push`. Use a WIP subject that passes the commit-msg hook, e.g. `chore(wip): save half-done cpf parser`.
   - Gitleaks and the commit-msg hook run on every commit. Never use `--no-verify`.
   - The repo is public, so a WIP push is public too: no secrets or private data.
   - Before opening the pull request, run `make pre-push BASE=origin/main`. Plain `make pre-push` would miss the units already saved. Then run `make pre-push` before each later push.
   - CI runs on every pull request, drafts included, so open the pull request only when it is ready for review.
5. Push: GitHub runs the full set on every push to a pull request. A push to a branch with no pull request runs no CI. After two rounds of fixes that stay red, report instead of looping.
6. After review approval: mutation on GitHub, changed code only where the tool can (`gh workflow run mutation.yml --ref <branch> -f units=<u>`).
7. Nightly: everything, with the mutation ratchet.

## Rules the code does not show

- `spec/` is the product contract. Never invent a rule. If the spec is silent, ambiguous or wrong, stop and write it up; do not guess in code.
- v1 is reference only, at tag `legacy-v1`. Nothing is ported.
- Generated files carry a `GENERATED` header. Change the generator, then `make generate`.
- Tests compare error **kinds**, never messages.
- Fix the code, never add a lint suppression or loosen a config. An exception needs approval from Pietro or bob (the coordinating agent) and its reason written in the config, next to it.
- Core packages have zero runtime dependencies and no network code (`make arch` checks both). Hand-written files stay at or under 500 lines.
- Commit subjects follow Conventional Commits (`feat`, `fix`, `refactor`, `test`, `docs`, `build`, `ci`, `chore`, `perf`, `style`, `revert`, `spec`).
- CI security (`docs/ci-security.md`): never add `pull_request_target` or `workflow_run`, never read a secret in a pull request workflow, start every workflow with `permissions: contents: read`, pin every action to a full SHA. Only push to `main`, scheduled and release jobs may use the self-hosted runner.

## Pull requests

- Branch: `<type>/<short-kebab-slug>`, with `<type>` one of `feat`, `fix`, `spec`, `docs`, `test`, `ci`, `refactor`, `chore`. Lowercase, no internal wave codes (`wave3a`, `phase8`).
- PR title: `<type>(<scope>): <imperative summary>`. Lowercase after the colon, 72 characters or fewer, no trailing period.
- PR description: follow `.github/pull_request_template.md`.

## Lanes

Each unit owns its directory: `packages/<lang>/` (Go: `packages/go/brasilinterface/`), `proofs/` (Lean), `docs/`, `tools/`. A change to one language does not edit another.

## Done

`CI ok` is green. It is the only required check.
