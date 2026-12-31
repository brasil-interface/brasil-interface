"""Tests for the docs site data: built before the site, never written by make generate."""

from pathlib import Path

import pytest

from tools.codegen import main, model, site_data
from tools.codegen.langs import docs
from tools.codegen.langs._docs_tables import tables

FILES = ["catalog.json", "cli-mcp.json", "sources.json", "stats.json", "tables.json"]


def test_run_writes_every_site_data_file(monkeypatch: pytest.MonkeyPatch) -> None:
    seen: list[Path] = []

    def record(path: Path, _text: str) -> None:
        seen.append(path)

    monkeypatch.setattr(main, "write", record)
    site_data.run()
    assert sorted(p.name for p in seen) == FILES
    assert all(p.parent == model.ROOT / docs.DATA_DIR for p in seen)


def test_make_generate_leaves_the_site_data_out() -> None:
    assert not [f for f in docs.render(model.load()) if f.startswith(docs.DATA_DIR)]


def test_a_function_gets_the_date_of_the_tables_it_reads() -> None:
    found = tables(model.load())
    assert [t["id"] for t in found["cest.get"]] == ["cest", "cestSegments"]
    assert found["cest.get"][0]["validUntil"] is None
    # a freight table ends on 20 January or 20 July
    assert str(found["freight.calculate"][0]["validUntil"])[5:] in {"01-20", "07-20"}
    assert [t["id"] for t in found["state.getCapital"]] == ["states"]
    assert [t["id"] for t in found["municipality.listByAreaCode"]] == ["areaCodes", "municipalities"]
    assert [t["id"] for t in found["cid10.isValid"]] == ["cid10"]
    assert [t["id"] for t in found["nfeCheck.checkItem"]] == ["cfop", "ncm"]
    assert "state.getRegions" not in found
    assert "cid10.format" not in found
    assert "cep.isValid" not in found
