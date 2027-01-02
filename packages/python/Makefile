# Unit python (brasil-interface, uv project). From the repo root:
#   nix develop .#python -c make ci UNIT=python
.DEFAULT_GOAL := help
SHELL := bash
.SHELLFLAGS := -euo pipefail -c

ROOT := $(abspath ../..)
# Address-space limit (KiB, ulimit -v) of each process of the mutant runs: 3 GiB. A test process needs less than 1.5 GiB. A
# mutant that eats memory without end gets a MemoryError, so its test fails and it is killed, not the whole runner.
MEMORY_KIB := 3145728

help: ## List targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

install: ## Install exact dependencies from uv.lock, core and apis
	uv sync --locked
	cd apis && uv sync --locked

fmt: ## Ruff format check (writes nothing), core and apis
	ruff format --check --extend-exclude apis .
	cd apis && ruff format --check .

lint: ## Ruff check (strict, no ignores), then pyright strict, core and apis
	ruff check --extend-exclude apis .
	pyright
	cd apis && ruff check . && pyright

tls-cert: ## Throwaway certificate for the HTTPS tests, made by openssl into apis/build/tls (run before test)
	mkdir -p apis/build/tls
	openssl req -x509 -newkey rsa:2048 -nodes -keyout apis/build/tls/key.pem -out apis/build/tls/cert.pem -days 1 -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1

test: tls-cert ## Unit tests and every conformance case in process, 100% line and branch coverage on src/, core and apis
	uv run --locked coverage run -m pytest -q
	uv run --locked coverage report
	cd apis && uv run --locked coverage run -m pytest -q
	cd apis && uv run --locked coverage report

# SHARD=k/3 (the workflow runs one job per part): 0/3 is core; 1/3 and 2/3 are apis, split by the first letter of the
# module with a pattern and its negation, so each mutant is in one part. With no SHARD, all of core and then all of apis.
ifneq ($(SHARD),)
ifeq ($(filter 0/3 1/3 2/3,$(SHARD)),)
$(error SHARD must be 0/3, 1/3 or 2/3, not "$(SHARD)")
endif
endif
MUTMUT_DIRS := $(if $(filter 1/3 2/3,$(SHARD)),,.) $(if $(filter 0/3,$(SHARD)),,apis)
MUTMUT_ONLY := $(if $(filter 1/3,$(SHARD)),'brasil_interface_apis.[a-h]*') $(if $(filter 2/3,$(SHARD)),'brasil_interface_apis.[!a-h]*')

# A half of apis adds up the mutants that ran: mutmut's own total also counts those of the other half. Elsewhere the total is
# mutmut's, so a mutant that never ran counts as not killed.
MUTMUT_TOTAL := $(if $(strip $(MUTMUT_ONLY)),.killed + .timeout + .survived + .no_tests + .suspicious + .segfault + .check_was_interrupted_by_user,.total - .skipped)

mutation: tls-cert ## mutmut over src/ of core and apis (nightly); writes mutation.json {"killed", "total"} summed over both (of SHARD) for the ratchet
	ulimit -v $(MEMORY_KIB); for dir in $(MUTMUT_DIRS); do (cd $$dir && uv run --locked mutmut run $(MUTMUT_ONLY) && uv run --locked mutmut export-cicd-stats); done
	jq -s '{killed: map(.killed + .timeout) | add, total: map($(MUTMUT_TOTAL)) | add}' $(MUTMUT_DIRS:%=%/mutants/mutmut-cicd-stats.json) > mutation.json

conformance: ## Shared runner (every case) for core and apis, then fresh-oracle fuzz of core
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)/apis
	cd $(ROOT) && python3 -E -s -m tools.conformance.fuzz $(CURDIR) --n 10000

oldest: export UV_PYTHON := 3.12
oldest: export UV_PYTHON_PREFERENCE := only-system
oldest: export UV_PROJECT_ENVIRONMENT := build/venv-oldest
oldest: tls-cert ## Unit tests and shared cases on Python 3.12, the oldest the packages promise: nix develop .#python-oldest -c make -C packages/python oldest
	uv run --locked pytest -q
	cd apis && uv run --locked pytest -q

ty: ## ty over core and apis, a quick check while editing, not the gate (pyright is)
	ty check src
	cd apis && ty check src

pack: ## Build wheel and sdist of both packages; fail if a runner or test module would ship (scripts/pack_check.py)
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; uv build --quiet --out-dir "$$tmp" && (cd apis && uv build --quiet --out-dir "$$tmp") && python3 -I $(ROOT)/scripts/pack_check.py "$$tmp"/*.whl "$$tmp"/*.tar.gz

ci: install fmt lint test conformance pack ## Everything CI runs for this unit

.PHONY: help oldest pack install fmt lint tls-cert test mutation conformance ty ci
