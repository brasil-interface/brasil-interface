# brasili

Command line and MCP server for Brazilian documents, municipalities, holidays, amounts in words, Pix codes, boletos and public APIs.

Install: https://brasil-interface.com.br/en/cli/ (install scripts, Homebrew, npm, WinGet, .deb, .rpm, Cargo, Nix).

```sh
brasili cpf is-valid 172.868.097-25
brasili municipality get-code-by-name "São Paulo" SP
brasili ibge list-states --json
brasili explain cnpj 12.ABC.345/01DE-35
brasili mcp
```

`--json` prints `{"returns": ...}`, or on a failure `{"error": {"kind", "function", "message", "rule"}}`. `rule` is the spec rule id that failed (`cpf.R3`). A request the CLI refuses before the library runs gets `C-OPT-1` (an undeclared key), `C-OPT-2` (an option of the wrong value or type) or `C-NORM-1` (an argument that is not text). A bad record field is `pixCode.R34`.

`brasili explain <domain> <value> [uf]` shows how the check digits are calculated: the characters, their values and weights, the sum, the remainder, any exception and the digit expected, each step with its spec rule id. `ie` and `rg` also take the state (`brasili explain ie 110.042.490.114 SP`). `vin` is explained in `strict` mode, and the output says so: `isValid` is permissive by default. `--json` gives the same facts. It exits 0 for a valid value, 1 for a wrong check digit (still with every step) or a value of the wrong form, and 2 for a domain with no check digit, with the list of those that have one. MCP clients call it as the op `explain` of the tool `inspect`.

`-` as the first argument reads one value per line from stdin. With `--column <name>`, it reads a CSV with a header line instead and uses that column; `--separator ';'` sets another separator (default `,`).

`brasili data list` names the bundled data tables. `brasili data export <table> --format csv|json` prints one table with its provenance: CSV on stdout and the provenance on stderr, or one JSON object. `data export` covers the 18 tables that have a file in `spec/data` (the names `data list` prints). A closed pipe, as in `| head`, ends the command quietly with exit 0.

`brasili scan [FILE]...` finds the CPFs and CNPJs in files or stdin and prints `file:line:column` and the mask of each, never the number. `--json` prints one object per line, and `--mask` prints the text with each document covered. It exits 0 when nothing is found, 1 when something is, and 2 when an input cannot be read.

`brasili pix-server [--port 8080]` runs a simulator of the Pix API for tests: it listens on 127.0.0.1 only, keeps everything in memory, and has no bank and no money. `POST /simulador/pagar/{txid}` pays a charge.

`brasili govbr-server [--port 8080] [--fault NAME]` runs a fake of the gov.br login for tests, on 127.0.0.1 only. It prints its issuer, then the id and the secret of the only client it takes. There is no login page, and the person is always the same invented one. `--fault` makes it send one kind of bad token (`expired`, `wrong-nonce`, `alg-none` and others), to test that your program refuses it.

`brasili mcp` serves the tools over stdio. The `api_call` tool, which makes network requests, is offered only with `--allow-network`.

## Data licences

The MIT licence covers the code. Some bundled tables have their own terms: CID-10 (rights of WHO, CBCD/FSP-USP and Edusp; the source says the files may not be sold), CBO (CC BY-ND 3.0) and the bank list (ODbL 1.0). Read [NOTICE](https://github.com/brasil-interface/brasil-interface/blob/main/NOTICE) and the table notices (`brasili notice` prints them) before you sell or charge for a product that contains them.
