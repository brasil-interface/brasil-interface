"""Print the mutants a limit stopped, not a failed assertion: they count as killed, so the log must say how many they are.

Usage: python3 -I bin/limit_kills.py build/infection.json
"""

import json
import sys
from pathlib import Path

report = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
groups = {
    "killed by the time limit": [m for m in report["killed"] if "[mutant-limit] Maximum" in m["processOutput"]],
    "killed by the memory limit": [m for m in report["killed"] if "[mutant-limit] Allowed" in m["processOutput"]],
    "timed out in Infection": report["timeouted"],
}
for name, mutants in groups.items():
    sys.stdout.write(f"{name}: {len(mutants)}\n")
    for mutant in mutants:
        m = mutant["mutator"]
        sys.stdout.write(f"  {m['originalFilePath']}:{m['originalStartLine']} {m['mutatorName']}\n")
