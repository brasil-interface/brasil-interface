# Unit csharp (BrasilInterface). From the repo root: nix develop .#csharp -c make ci UNIT=csharp
.DEFAULT_GOAL := help
SHELL := bash
.SHELLFLAGS := -euo pipefail -c

export DOTNET_CLI_TELEMETRY_OPTOUT := 1
export DOTNET_NOLOGO := 1
# The Nix shell inherits DOTNET_ROOT from the host, which can point at another SDK install.
unexport DOTNET_ROOT

ROOT := $(abspath ../..)
SLN := BrasilInterface.sln
TESTS := tests/BrasilInterface.Tests
EVAL := eval/BrasilInterface.Eval
APIS_TESTS := apis/tests/BrasilInterface.Apis.Tests
APIS_EVAL := apis/eval/BrasilInterface.Apis.Eval
GENERATED_CS := $(wildcard eval/BrasilInterface.Eval/*.g.cs apis/eval/BrasilInterface.Apis.Eval/*.g.cs) src/BrasilInterface/Data.g.cs src/BrasilInterface/MunicipalityMunicipalitiesData.g.cs

help: ## List targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

restore: ## Restore exact NuGet packages from the committed lock files
	dotnet restore $(SLN) --locked-mode

fmt: ## dotnet format check (writes nothing); verifies *.g.cs whitespace explicitly
	dotnet format $(SLN) --verify-no-changes
	dotnet format whitespace $(SLN) --verify-no-changes --include-generated --include $(GENERATED_CS)

lint: ## Build every project with warnings as errors (analyzers at latest-all)
	dotnet build $(SLN) -c Release --no-restore -warnaserror

test: ## xUnit and every conformance case in process, 100% line and branch coverage of the library (coverlet, gated in the test project)
	dotnet test $(TESTS) -c Release --no-restore -p:CollectCoverage=true
	dotnet test $(APIS_TESTS) -c Release --no-restore -p:CollectCoverage=true

# SHARD=k/6 (the workflow runs one job per part): 0 to 2 mutate a third of the core's files each, 3 to 5 a third of
# those of apis. Files go largest first, each to the next part in turn, so every job computes the same split and each
# file is in one part. With no SHARD, all of the core and then all of apis.
ifneq ($(SHARD),)
ifeq ($(filter 0/6 1/6 2/6 3/6 4/6 5/6,$(SHARD)),)
$(error SHARD must be 0/6 to 5/6, not "$(SHARD)")
endif
endif
# Heap limit of each .NET process of a mutation run: 3 GiB. The test hosts of a normal run stay near 2 GiB at most. A mutant that
# eats memory without end gets an OutOfMemoryException, so its test fails and it is killed, not the whole runner. (Not ulimit -v:
# .NET reserves far more address space than it uses.)
HEAP_BYTES := 0xC0000000
STRYKER := $(if $(filter 3/6 4/6 5/6,$(SHARD)),,stryker-config) $(if $(filter 0/6 1/6 2/6,$(SHARD)),,stryker-apis-config)
STRYKER_SRC := $(if $(filter 3/6 4/6 5/6,$(SHARD)),apis/src/BrasilInterface.Apis,src/BrasilInterface)

# The files of part SHARD, relative to their project; empty with no SHARD.
STRYKER_FILES = $(if $(SHARD),$(shell cd $(STRYKER_SRC) && find . \( -name obj -o -name bin \) -prune -o -name '*.cs' ! -name '*.g.cs' -printf '%s %P\n' \
	| LC_ALL=C sort -k1,1nr -k2 | awk '(NR - 1) % 3 == $(firstword $(subst /, ,$(SHARD))) % 3 {print $$2}'))

mutation: ## Stryker.NET over src/ and apis/src (nightly); writes mutation.json {"killed", "total"} summed over both (of SHARD) for the ratchet
	dotnet tool restore
	for config in $(STRYKER); do DOTNET_GCHeapHardLimit=$(HEAP_BYTES) dotnet stryker --config-file $$config.json --output reports/$$config $(STRYKER_FILES:%=--mutate %); done
	python3 -I -c 'import glob, json; m = [x for p in "$(STRYKER)".split() for r in [json.load(open(glob.glob(f"reports/{p}/**/mutation-report.json", recursive=True)[0]))] for f in r["files"].values() for x in f["mutants"] if x["status"] not in ("Ignored", "CompileError")]; json.dump({"killed": sum(x["status"] in ("Killed", "Timeout") for x in m), "total": len(m)}, open("mutation.json", "w"))'

conformance: ## Shared runner (every case) for core and apis, then fresh-oracle fuzz
	dotnet build $(EVAL) -c Release --no-restore -warnaserror
	dotnet build $(APIS_EVAL) -c Release --no-restore -warnaserror
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)
	cd $(ROOT) && python3 -E -s -m tools.conformance.run $(CURDIR)/apis
	cd $(ROOT) && python3 -E -s -m tools.conformance.fuzz $(CURDIR) --n 10000

# Its own lock file, not committed: the committed ones are for .NET 10.
OLDEST := -c Release -p:TestFramework=net8.0 -p:NuGetLockFilePath=obj/net8.0.lock.json -p:RunAnalyzers=false
oldest: ## Unit tests and shared cases on .NET 8, the oldest the packages promise (run restore again after it): nix develop .#csharp-oldest -c make -C packages/csharp oldest
	dotnet test $(TESTS) $(OLDEST)
	dotnet test $(APIS_TESTS) $(OLDEST)

pack: ## Pack the library as a nupkg; fail if it holds a table without its notice (scripts/pack_check.py)
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; dotnet pack src/BrasilInterface/BrasilInterface.csproj -c Release -o "$$tmp" && python3 -I $(ROOT)/scripts/pack_check.py "$$tmp"/*.nupkg

ci: restore fmt lint test conformance pack ## Everything CI runs for this unit

.PHONY: help oldest restore fmt lint test mutation conformance pack ci
