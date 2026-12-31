"""The date of each table a function reads, for its docs page: written with the site data, from spec/data."""

import json
from typing import Any, cast

from tools.codegen import model

# These read their area's tables, besides the functions that name the rule of the table.
READING_KINDS = {"lookup", "list", "inspect"}
# The five regions are a list of their own.
NOT_READERS = {"state.getRegions"}
# Functions that read a table neither their kind nor their rules point to.
OTHER_READERS = {
    "cid10.isValid": {"cid10"},
    "municipality.listByAreaCode": {"areaCodes"},
    "nfeCheck.checkItem": {"cfop", "ncm"},
    "pixCharge.buildDue": {"pixKeyAreaCodes"},
    "pixCharge.buildImmediate": {"pixKeyAreaCodes"},
}


def tables(domains: list[model.Domain]) -> dict[str, list[dict[str, str | None]]]:
    """Return the tables each function reads: those its rules name, or those of its area for a lookup."""
    all_tables: list[tuple[str, dict[str, str | None]]] = []
    for path in sorted((model.ROOT / "spec/data").glob("*.json")):
        table = cast("dict[str, Any]", json.loads(path.read_text()))
        columns = table["columns"]
        ends: list[str | None] = [None]
        if "validUntil" in columns:
            ends = [row[columns.index("validUntil")] for row in table["rows"]]
        # a row with no end is in force, so the table has no last day
        days = [day for day in ends if day is not None]
        last = max(days) if len(days) == len(ends) else None
        entry = {"id": path.stem, "version": table["dataVersion"], "validUntil": last}
        all_tables.append((table["rule"], entry))
    found = {
        fn.id: [
            entry
            for rule, entry in all_tables
            if rule in fn.rules
            or (fn.kind in READING_KINDS and rule.split(".")[0] == d.id)
            or entry["id"] in OTHER_READERS.get(fn.id, set[str]())
        ]
        for d in domains
        for fn in d.functions
        if fn.id not in NOT_READERS
    }
    return {fn_id: entries for fn_id, entries in found.items() if entries}
