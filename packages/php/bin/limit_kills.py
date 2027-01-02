"""Print the killed mutants no failed test reported: they count as killed, so the log must say how many they are.

A failed test ends with PHPUnit's result line ("Tests: 3, Assertions: 2, Failures: 1"). A process that a limit stopped,
or that crashed, ends without it. A test can also fail because memory ran out, so that text is looked for as well.

Usage: python3 -I bin/limit_kills.py build/infection.json
"""

import json
import re
import sys
from pathlib import Path
from typing import Any

RESULT = re.compile(r"Tests: \d+, Assertions: \d+")
MEMORY = re.compile(r"out of memory|cannot allocate memory|allowed memory size", re.IGNORECASE)
TIME = "[mutant-limit] Maximum"


def group(mutant: dict[str, Any]) -> str | None:
    """Return how the mutant died, or None when a test failed."""
    output = mutant["processOutput"]
    if TIME in output:
        return "killed by the time limit"
    if MEMORY.search(output):
        return "killed with a memory error"
    return None if RESULT.search(output) else "killed with no test result"


report = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
groups: dict[str, list[dict[str, Any]]] = {
    "killed by the time limit": [],
    "killed with a memory error": [],
    "killed with no test result": [],
    "timed out in Infection": report["timeouted"],
}
for killed in report["killed"]:
    if name := group(killed):
        groups[name].append(killed)
for name, mutants in groups.items():
    sys.stdout.write(f"{name}: {len(mutants)}\n")
    for mutant in mutants:
        m = mutant["mutator"]
        sys.stdout.write(f"  {m['originalFilePath']}:{m['originalStartLine']} {m['mutatorName']}\n")
        if name.startswith("killed with"):
            sys.stdout.write(f"    {mutant['processOutput'].strip()[-300:]!r}\n")
