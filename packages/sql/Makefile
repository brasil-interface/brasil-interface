# Unit sql: the PostgreSQL script. From the repo root: nix develop .#sql -c make ci UNIT=sql
SHELL := bash
.SHELLFLAGS := -euo pipefail -c
DATA := .postgres
SOCKET := $(or $(TMPDIR),/tmp)

# A server of its own, on a socket only: no network port, and no other database is touched.
test: $(DATA)/PG_VERSION ## The shared CPF and CNPJ cases, on a local PostgreSQL server
	@pg_ctl -D $(DATA) -o "-k $(SOCKET) -c listen_addresses=''" -l $(DATA)/log -w start >/dev/null
	@trap 'pg_ctl -D $(DATA) -m fast stop >/dev/null' EXIT; psql -X -q -h $(SOCKET) -U postgres -d postgres -f test.sql

$(DATA)/PG_VERSION:
	initdb -D $(DATA) -U postgres -E UTF8 --locale=C --auth=trust >/dev/null

ci: test

.PHONY: test ci
