"""Every model function has PT-BR, EN and ES MDX pages, guides, playground, and JSON data. Stdlib only.

It also checks the facts the pages write by hand: the oldest version of each language and the year of the payroll tables.
"""

import json
import re
import sys
from pathlib import Path

from tools.codegen import model

HERE = Path(__file__).resolve().parent
SITE = HERE / "src/content/docs"
DATA = HERE / "src/data/generated"

STATIC_PAGES = (
    "index.mdx",
    "en/index.mdx",
    "es/index.mdx",
    "playground/index.mdx",
    "en/playground/index.mdx",
    "es/playground/index.mdx",
    "cli/index.mdx",
    "en/cli/index.mdx",
    "es/cli/index.mdx",
    "cli/referencia.mdx",
    "en/cli/reference.mdx",
    "es/cli/referencia.mdx",
    "mcp/index.mdx",
    "en/mcp/index.mdx",
    "es/mcp/herramientas.mdx",
    "mcp/ferramentas.mdx",
    "en/mcp/tools.mdx",
    "es/mcp/index.mdx",
    "cli/pix-server.mdx",
    "en/cli/pix-server.mdx",
    "es/cli/pix-server.mdx",
    "sql/index.mdx",
    "en/sql/index.mdx",
    "es/sql/index.mdx",
)

# language: where its package states the oldest version it runs on
FLOORS = {
    "Python": ("packages/python/pyproject.toml", r'requires-python = ">=([\d.]+)"'),
    "Java": ("packages/java/parent/pom.xml", r"<maven.compiler.release>(\d+)<"),
    "PHP": ("packages/php/composer.json", r'"php": "\^([\d.]+)"'),
    "Ruby": ("packages/ruby/brasil_interface.gemspec", r'required_ruby_version = ">= ([\d.]+)"'),
    "Dart": ("packages/dart/pubspec.yaml", r"sdk: \^(\d+\.\d+)"),
}


def stale_facts() -> list[str]:
    """Return the facts written by hand in the pages that the packages or the spec no longer support."""
    stale: list[str] = []
    landing = (HERE / "src/components/LandingMatrix.astro").read_text()
    for lang, (rel, pattern) in FLOORS.items():
        found = re.search(pattern, (model.ROOT / rel).read_text())
        if not found or f"floor: '{lang} {found[1]}+'" not in landing:
            stale.append(f"LandingMatrix.astro: the oldest {lang} is not the one in {rel}")
    payroll = json.loads((model.ROOT / "spec/domains/payroll/contract.json").read_text())
    outside = {
        a["month"]
        for c in payroll["cases"]
        if c["expect"].get("error", {}).get("kind") == "out_of_range"
        for a in c["args"]
    }
    if "2027-01" not in outside or "2026" not in (HERE / "src/components/DataNotes.astro").read_text():
        stale.append("DataNotes.astro: the payroll note says 2026 only, and no case of payroll refuses 2027-01")
    return stale


def main() -> int:
    missing = [p for p in STATIC_PAGES if not (SITE / p).exists()]
    for name in ("catalog.json", "stats.json", "sources.json", "cli-mcp.json", "tables.json"):
        path = DATA / name
        if not path.exists():
            missing.append(f"src/data/generated/{name}")
        else:
            json.loads(path.read_text())
    for d in model.load():
        for fn in d.functions:
            for rel in (
                f"funcoes/{d.id}/{fn.op}.mdx",
                f"en/functions/{d.id}/{fn.op}.mdx",
                f"es/funciones/{d.id}/{fn.op}.mdx",
            ):
                page = SITE / rel
                if not page.exists() or f'title: "{fn.id}"' not in page.read_text():
                    missing.append(rel)
    for rel in missing:
        print(f"missing or wrong page: {rel}")
    stale = stale_facts()
    for fact in stale:
        print(f"outdated: {fact}")
    if not missing:
        print("ok: every function has PT-BR, EN and ES pages, guides, playground, and JSON data")
    return 1 if missing or stale else 0


if __name__ == "__main__":
    sys.exit(main())
