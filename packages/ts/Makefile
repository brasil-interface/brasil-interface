# Unit ts (@brasil-interface/core, and @brasil-interface/apis in apis/). From the repo root: nix develop .#ts -c make ci UNIT=ts
.DEFAULT_GOAL := help
SHELL := bash
.SHELLFLAGS := -euo pipefail -c

ROOT := $(abspath ../..)
BIN := ./node_modules/.bin

help: ## List targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

install: ## Install exact dependencies from package-lock.json
	npm ci

fmt: ## Biome format check (writes nothing)
	$(BIN)/biome format .

# Biome runs its `all` preset. Off in biome.json, and why:
#   noMagicNumbers: weights, moduli and digit positions are the spec's own numbers.
#   noSecrets: flags synthetic document numbers in tests.
#   useImportExtensions: NodeNext needs .js specifiers, the rule wants .ts.
#   noNamespaceImport, noReExportAll, noBarrelFile: the public API is `export * as cpf` namespaces.
#   useExportsLast: exported types come first, and generated pins pair each type with its value.
#   noTernary: style only.
#   The two eval.ts and tests may import Node modules; vitest.config.ts must default-export.
lint: ## Biome lint, then tsc type check (no emit)
	$(BIN)/biome lint --error-on-warnings .
	$(BIN)/tsc --noEmit -p tsconfig.json

test: ## Vitest: unit tests plus every conformance case in process, 100% coverage on both src/ (vitest.config.ts)
	$(BIN)/vitest run

build: ## Compile both packages to their dist/
	npm run build

conformance: build ## Shared runner (every case), then fresh-oracle fuzz
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)/apis
	cd $(ROOT) && python3 -E -s -m tools.conformance.fuzz $(CURDIR) --n 10000

# SHARD=k/3 (the workflow runs one job per part): mutate a third of the files `mutate` in stryker.config.json names. Files go
# largest first, each to the next part in turn, so every job computes the same split and each file is in one part.
ifneq ($(SHARD),)
ifeq ($(filter 0/3 1/3 2/3,$(SHARD)),)
$(error SHARD must be 0/3 to 2/3, not "$(SHARD)")
endif
endif
comma := ,
empty :=
MUTATE = $(if $(SHARD),$(shell find src apis/src \( -path src/generated -o -path apis/src/generated \) -prune -o -name '*.ts' ! -path src/eval.ts ! -path apis/src/eval.ts -printf '%s %p\n' \
	| LC_ALL=C sort -k1,1nr -k2 | awk '(NR - 1) % 3 == $(firstword $(subst /, ,$(SHARD))) {print $$2}'))

mutation: install ## Stryker over src/ (nightly); writes mutation.json {"killed", "total"} (of SHARD) for the ratchet
	$(BIN)/stryker run $(if $(MUTATE),--mutate $(subst $(empty) $(empty),$(comma),$(MUTATE)))
	jq '[.files[].mutants[] | select(.status != "Ignored" and .status != "CompileError")] | {killed: map(select(.status == "Killed" or .status == "Timeout")) | length, total: length}' reports/mutation/mutation.json > mutation.json

oldest: ## Unit tests and shared cases on Node 20, the oldest the packages promise, after install and build: nix develop .#ts-oldest -c make -C packages/ts oldest
	node -e 'if (!process.version.startsWith("v20.")) throw new Error(`this is Node ${process.version}, not 20`)'
	$(BIN)/vitest run --coverage.enabled=false
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)/apis

pack: build ## Pack both packages; fail if a runner or test module would ship (scripts/pack_check.py)
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; npm pack --pack-destination "$$tmp" && (cd apis && npm pack --pack-destination "$$tmp") && python3 -I $(ROOT)/scripts/pack_check.py "$$tmp"/*.tgz

ci: install fmt lint test conformance pack ## Everything CI runs for this unit

.PHONY: help oldest pack install fmt lint test build conformance mutation ci
