"""Write the docs site data, docs/src/data/generated/*.json, from the spec.

The data joins every area, so it is not committed (two pull requests that add areas would both change it).
The docs unit writes it before it checks, tests or builds the site (docs/Makefile, `data`).

Usage: python3 -E -s -m tools.codegen.site_data (from the repo root)
"""

import json

from tools.codegen import main, model
from tools.codegen.langs import docs
from tools.codegen.langs._docs_tables import tables


def run() -> None:
    """Write every site data file."""
    domains = model.load()
    for rel, text in docs.site_data(domains).items():
        main.write(model.ROOT / rel, text)
    main.write(model.ROOT / docs.DATA_DIR / "tables.json", json.dumps(tables(domains), indent=2) + "\n")


if __name__ == "__main__":
    run()
