"""Build spec/data/court.json from the archived CNJ texts, or check that it still matches.

Usage: python3 -I spec/tools/court_data.py [--write | --check]

Two archived texts. The sha256 of the PDF and of the page is in spec/evidence/index.json, that of the text layer here:
- cnj-res-65-2008-compilada.txt, the text layer of the compiled Resolução CNJ 65/2008. Annexes I to VII print one
  example process number per court, and the `JTR` in it is the code. This text alone decides the codes.
- cnj-tribunais.html, the CNJ directory of courts: the current name and, where it prints one, the acronym.

Each annex label is matched to a directory name by its words, and each TRE to the court of justice of the same TR. The
directory has no acronym for the 27 TREs and does not list the 12 military circuits: those labels are ours (DEC-752).
"""

from __future__ import annotations

import hashlib
import html
import json
import re
import sys
from pathlib import Path
from typing import Final

ROOT: Final = Path(__file__).resolve().parents[2]
EVIDENCE: Final = ROOT / "spec/evidence"
OUT: Final = ROOT / "spec/data/court.json"
EXPECTED_CODES: Final = 107
TEXT_SHA256: Final = "6239ba8bf7e9a8462c8008173bc3448665b272411c75f0c82b7a0cdaa316e78d"

ANNEX: Final = re.compile(r"(?im)^\s*anexo\s+(I{1,3}|IV|VI{0,2}|VIII)\s*$")
CODE: Final = re.compile(r"0{4}100-15\.2008\.(\d)\.?(\d\d)\.0000")
# What each annex prints around the labels: the page footer, the notes, the number columns and "ou".
NOTES: Final = re.compile(r"(?s)\n1\n  A numeração dos processos constante.*?Página \d+ de \d+")
NOISE: Final = re.compile(r"NNNNNNN\S*|\S*\(\d+[^)]*\)\S*|\b0*100\S*|-15\.2008\S*|\bou\b|CNJ +Página \d+ de \d+|\s\d\s")
# The first-instance bodies come after the courts of each annex and have no fixed TR.
FIRST_INSTANCE: Final = re.compile(
    r"Turma Recursal|Subseção|Vara do Trabalho|Zona Eleitoral|Auditoria Militar|Foro de Origem"
)
LABEL: Final = re.compile(
    r"(?=Supremo Tribunal|Conselho (?:Nac|da J|Sup)|Superior Tribunal|(?<!Superior )Tribunal (?:Sup|Reg|de J)"
    r"|TRF da|TRT da|(?<!\d)\d+ª Circ)"
)
FILLER: Final = {"do", "de", "da", "dos", "Estado", "e", "Territórios"}

HEAD: Final = {
    "id": "data.court",
    "dataVersion": "2022-10-10",
    "sources": [
        {"id": "cnj-res-65-2008-compilada", "locator": "Anexos I a VII: o campo JTR do número de cada tribunal"},
        {"id": "cnj-tribunais", "locator": "nome e sigla de cada tribunal"},
    ],
    "licence": "Official legal and administrative texts: Lei 9.610/1998, art. 8º, IV",
    "copyDuty": {
        "needs": "none",
        "reason": "Codes and names from a CNJ resolution and the CNJ court directory. Lei 9.610/1998, art. 8º, IV "
        "keeps official acts out of copyright (DEC-752).",
    },
    "rule": "court.R2",
    "columns": ["code", "branch", "court", "acronym", "name"],
}


def words(name: str) -> tuple[str, ...]:
    """Return the words of a court name that tell it apart, so `do Mato Grosso` equals `de Mato Grosso`."""
    full = name.replace("TRF da", "Tribunal Regional Federal da").replace("TRT da", "Tribunal Regional do Trabalho da")
    return tuple(w for w in full.split() if w not in FILLER)


def annex_labels() -> dict[str, str]:
    """Return the label the annexes print for each JTR code."""
    text = (EVIDENCE / "cnj-res-65-2008-compilada.txt").read_text(encoding="utf-8")
    parts = ANNEX.split(text)
    out: dict[str, str] = {}
    for number, raw in zip(parts[1::2], parts[2::2], strict=True):
        if number.upper() == "VIII":
            continue
        body = NOTES.sub("\n", raw)
        codes = [j + tr for j, tr in CODE.findall(body)]
        rows = body[body.rindex("\n", 0, body.index("0000100-15.2008")) :]  # past the annex title
        plain = " ".join(NOISE.sub(" ", rows).split())
        labels = [s.strip() for s in LABEL.split(FIRST_INSTANCE.split(plain)[0]) if LABEL.match(s)]
        if len(codes) != len(labels):
            sys.exit(f"court_data: annex {number} has {len(codes)} codes and {len(labels)} labels: {labels}")
        out.update(zip(codes, labels, strict=True))
    return out


def directory() -> dict[tuple[str, ...], tuple[str, str]]:
    """Return the name and the acronym (or an empty string) of each court in the CNJ directory, by its words."""
    page = (EVIDENCE / "cnj-tribunais.html").read_text(encoding="utf-8")
    page = re.sub(r"(?s)<(script|style).*?</\1>|<!--.*?-->", "", page)
    out: dict[tuple[str, ...], tuple[str, str]] = {}
    for line in re.sub(r"<[^>]+>", "\n", page).splitlines():
        entry = re.fullmatch(
            r"((?:Supremo |Superior )?(?:Tribunal|Conselho) .+?)(?: \(([A-Z]+\d*)\))?",
            " ".join(html.unescape(line).split()),
        )
        if entry:
            out[words(entry.group(1))] = (entry.group(1), entry.group(2) or "")
    return out


def build_rows() -> list[list[str]]:
    """Return the table rows in ascending code order."""
    labels, names = annex_labels(), directory()
    rows: list[list[str]] = []
    for code, label in sorted(labels.items()):
        if code[0] == "7" and code != "700":  # the directory does not list the military circuits
            name, acronym = label, label.split()[0] + " CJM"
        elif words(label) not in names:
            sys.exit(f"court_data: {code} {label!r} is not in the CNJ directory")
        else:
            name, acronym = names[words(label)]
        if code == "200":  # the directory prints the CNJ's own name without its acronym
            acronym = "CNJ"
        if code[0] == "6" and code != "600":
            state = names[words(labels["8" + code[1:]])]
            if words(state[0])[2:] != words(name)[3:]:
                sys.exit(f"court_data: {code} and 8{code[1:]} are not the same state: {name!r}, {state[0]!r}")
            acronym = "TRE-" + state[1][2:4]
        rows.append([code, code[0], code[1:], acronym, name])
    if len(rows) != EXPECTED_CODES or not all(all(r) for r in rows):
        sys.exit(f"court_data: {len(rows)} rows, expected {EXPECTED_CODES} with every column filled")
    return rows


def check_archive() -> None:
    """Fail if an archived file is not the one that was read: the originals and the text layer of the PDF."""
    entries = json.loads((EVIDENCE / "index.json").read_text(encoding="utf-8"))["sources"]
    for source in ("cnj-res-65-2008-compilada", "cnj-tribunais"):
        part = next(e for e in entries if e["id"] == source)["parts"][0]
        if hashlib.sha256((EVIDENCE / part["original"]).read_bytes()).hexdigest() != part["sha256"]:
            sys.exit(f"court_data: {part['original']} does not match its sha256 in evidence/index.json")
    if hashlib.sha256((EVIDENCE / "cnj-res-65-2008-compilada.txt").read_bytes()).hexdigest() != TEXT_SHA256:
        sys.exit("court_data: cnj-res-65-2008-compilada.txt does not match its sha256")


def build() -> str:
    """Return the text of spec/data/court.json built from the archived texts."""
    head = json.dumps(HEAD, ensure_ascii=False, indent=2)[:-2]  # drop the closing brace
    rows = ",\n    ".join(json.dumps(r, ensure_ascii=False) for r in build_rows())
    return head + ',\n  "rows": [\n    ' + rows + "\n  ]\n}\n"


def main() -> None:
    """Write the table with --write, or check that it equals the build from the archived texts."""
    check_archive()
    text = build()
    if "--write" in sys.argv:
        OUT.write_bytes(text.encode("utf-8"))
        sys.stdout.write(f"wrote {OUT.relative_to(ROOT)} ({EXPECTED_CODES} rows)\n")
        return
    if not OUT.exists() or OUT.read_bytes() != text.encode("utf-8"):
        sys.exit("court_data: spec/data/court.json does not equal the archived texts; run --write")
    sys.stdout.write(f"court_data: spec/data/court.json equals the archived texts ({EXPECTED_CODES} rows)\n")


if __name__ == "__main__":
    main()
