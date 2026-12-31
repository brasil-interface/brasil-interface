"""The date of each table a function reads, for its docs page: written with the site data, from spec/data."""

import json
from typing import Any, cast

from tools.codegen import model


def tables(domains: list[model.Domain]) -> dict[str, list[dict[str, str | None]]]:
    """Return the tables behind each function: the ones whose rule the function follows."""
    by_rule: dict[str, list[dict[str, str | None]]] = {}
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
        by_rule.setdefault(table["rule"], []).append(entry)
    found = {fn.id: [t for rule in fn.rules for t in by_rule.get(rule, [])] for d in domains for fn in d.functions}
    return {fn_id: entries for fn_id, entries in found.items() if entries}
