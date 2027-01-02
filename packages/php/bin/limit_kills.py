"""Print the mutants a time limit stopped, not a test: they count as killed, so the log must say how many they are.

A mutant stopped by the 2 GiB memory limit is not in the count: PHP then ends at once, and nothing in Infection's report
tells it from a failed test.

Usage: python3 -I bin/limit_kills.py build/infection.json
"""

import json
import sys
from pathlib import Path

report = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
groups = {
    "killed by the time limit": [m for m in report["killed"] if "[mutant-limit] Maximum" in m["processOutput"]],
    "timed out in Infection": report["timeouted"],
}
for name, mutants in groups.items():
    sys.stdout.write(f"{name}: {len(mutants)}\n")
    for mutant in mutants:
        m = mutant["mutator"]
        sys.stdout.write(f"  {m['originalFilePath']}:{m['originalStartLine']} {m['mutatorName']}\n")
