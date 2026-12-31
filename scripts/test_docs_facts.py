"""The facts the docs pages write by hand: the oldest version of each language, and the year of the payroll tables.

Here and not in the docs unit, because a change to one package or to the spec must not leave them stale.
"""

import json
import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
COMPONENTS = ROOT / "docs/src/components"

# language: where its package states the oldest version it runs on
FLOORS = {
    "Python": ("packages/python/pyproject.toml", r'requires-python = ">=([\d.]+)"'),
    "Java": ("packages/java/parent/pom.xml", r"<maven\.compiler\.release>(\d+)<"),
    "PHP": ("packages/php/composer.json", r'"php": "\^([\d.]+)"'),
    "Ruby": ("packages/ruby/brasil_interface.gemspec", r'required_ruby_version = ">= ([\d.]+)"'),
    "Dart": ("packages/dart/pubspec.yaml", r"sdk: \^(\d+\.\d+)"),
}


@pytest.mark.parametrize("lang", FLOORS)
def test_the_landing_page_names_the_oldest_version_of_each_language(lang: str) -> None:
    rel, pattern = FLOORS[lang]
    found = re.search(pattern, (ROOT / rel).read_text())
    assert found is not None
    assert f"floor: '{lang} {found[1]}+'" in (COMPONENTS / "LandingMatrix.astro").read_text()


def test_payroll_still_refuses_2027_as_the_note_in_data_notes_says() -> None:
    contract = json.loads((ROOT / "spec/domains/payroll/contract.json").read_text())
    refused = [
        c["args"][0]["month"] for c in contract["cases"] if c["expect"].get("error", {}).get("kind") == "out_of_range"
    ]
    assert "2027-01" in refused
