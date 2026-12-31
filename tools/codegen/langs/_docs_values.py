"""Contract values written as source code, for the examples of the docs."""

import json
import re
from typing import cast

from tools.codegen import model, names
from tools.codegen.langs import go
from tools.codegen.langs._java_records import NULLABLE

NULL = {"python": "None", "ruby": "nil", "elixir": "nil", "go": "nil", "rust": "None"}
# How a list is written in the languages that do not use [ ].
LISTS = {"java": ("List.of(", ")"), "go": ("[]string{", "}"), "rust": ("&[", "]")}
# What a quoted text must escape, besides what JSON does, so that it is not read as an expression inside the text.
INTERPOLATION = {"php": r"\$", "dart": r"\$", "ruby": r"#(?=[{$@])", "elixir": r"#(?=\{)"}
SNAKE = {"python", "rust", "ruby", "elixir"}
# The C# records made with a constructor. The others are set by property.
CSHARP_POSITIONAL = {
    "ActionPlanQuery",
    "BndesDatasetSearchQuery",
    "DailyRatesQuery",
    "DcaQuery",
    "HomeLoanRatesQuery",
    "IbsCbsInput",
    "NfeCheckInput",
    "NfeCheckItemInput",
    "RevenueQuery",
    "RgfQuery",
    "RreoQuery",
    "SidraClassificationFilter",
    "SidraQuery",
    "TenderQuery",
}
WIDTH = 90
# The indent of each language; two spaces where it is not listed.
INDENTS = {"go": "\t", "python": "    ", "java": "    ", "php": "    ", "csharp": "    ", "rust": "    "}


def text(lang: str, value: str) -> str:
    """Return a quoted text."""
    quoted = json.dumps(value, ensure_ascii=False)
    pattern = INTERPOLATION.get(lang)
    return re.sub(pattern, r"\\\g<0>", quoted) if pattern else quoted


def scalar(lang: str, value: object) -> str:
    """Return a value that is not a record or a list."""
    if value is None:
        return NULL.get(lang, "null")
    if isinstance(value, bool):
        return str(value) if lang == "python" else str(value).lower()
    return text(lang, value) if isinstance(value, str) else str(value)


def wrapped(lang: str, opening: str, parts: list[str], closing: str, pad: str = "") -> str:
    """Return parts between brackets, one on each line when they do not fit on one."""
    if not parts:
        return opening + closing
    line = f"{opening}{pad}{', '.join(parts)}{pad}{closing}"
    if len(line) <= WIDTH and "\n" not in line:
        return line
    ind = INDENTS.get(lang, "  ")
    comma = "" if lang == "java" or (lang == "csharp" and closing == ")") else ","  # these take none after an argument
    body = ",\n".join(ind + p.replace("\n", f"\n{ind}") for p in parts)
    return f"{opening}\n{body}{comma}\n{closing}"


def record_type(lang: str, d: model.Domain, name: str, ns: str) -> str:
    """Return the name of a record, as a caller of the domain writes it."""
    if lang in {"php", "csharp"}:
        return name
    if lang == "go":
        return go.go_type(d, f"record<{name}>")
    if lang == "elixir":
        return f"{ns}.{name.removeprefix(names.pascal(d.id))}"
    return f"{ns}{'::' if lang in {'rust', 'ruby'} else '.'}{name}"


def enum_value(lang: str, field: str, value: str, ns: str) -> str:
    """Return a member of an enum, which is named after its field. The languages with no enum type take its text."""
    typ, member = names.pascal(field), names.pascal(value)
    return {
        "java": f"{typ}.{names.upper_snake(value)}",
        "php": f"{typ}::{member}",
        "csharp": f"{typ}.{member}",
        "go": f"{ns}.{typ.removesuffix('Type')}{member}",
        "rust": f"{ns}::{typ}::{member}",
        "dart": f"{ns}.{typ}.{value}",
    }.get(lang, text(lang, value))


def java_field(record: str, typ: str, written: str | None) -> str:
    """Return one argument of a Java record: they are positional, so an absent field is written too."""
    optional = model.inner(typ, "optional")
    if written is None:
        return "null" if record in NULLABLE else "Optional.empty()"
    if optional is None:
        return written
    boxed = f"{written}L" if optional == "int" else written
    return boxed if record in NULLABLE else f"Optional.of({boxed})"


def rust_field(typ: str, written: str | None) -> str:
    """Return one field of a Rust record: they own their text, and an absent one is written too."""
    if written is None:
        return "None"
    if written.startswith('"'):
        written += ".into()"
    elif written.startswith("&["):
        written = f"vec!{written[1:]}"
    return written if model.inner(typ, "optional") is None else f"Some({written})"


def record(lang: str, d: model.Domain, name: str, value: dict[str, object], ns: str) -> str:
    """Return the construction of a record argument."""
    fields = d.types[name]
    typ = record_type(lang, d, name, ns)
    given = {
        k: enum_value(lang, k, str(value[k]), ns) if "enum<" in t else literal(lang, d, t, value[k], ns)
        for k, t in fields.items()
        if value.get(k) is not None
    }
    if lang == "java":
        return wrapped(lang, f"new {typ}(", [java_field(name, t, given.get(k)) for k, t in fields.items()], ")")
    if lang == "rust":
        return wrapped(
            lang, f"{typ} {{", [f"{names.snake(k)}: {rust_field(t, given.get(k))}" for k, t in fields.items()], "}", " "
        )
    if lang == "csharp" and name in CSHARP_POSITIONAL:
        shown = given if d.package == "apis" else {k: given.get(k, "null") for k in fields}
        return wrapped(lang, f"new {typ}(", [f"{names.pascal(k)}: {v}" for k, v in shown.items()], ")")
    if lang == "go":
        given = {
            k: f"&{names.camel(k)}" if model.inner(fields[k], "optional") and "{" not in v else v
            for k, v in given.items()
        }
    named = {
        (names.snake(k) if lang in SNAKE else names.pascal(k) if lang in {"go", "csharp"} else k): v
        for k, v in given.items()
    }
    opening, sep, closing, pad = {
        "ts": ("{", ": ", "}", " "),
        "python": (f"{typ}(", "=", ")", ""),
        "php": (f"new {typ}(", ": ", ")", ""),
        "csharp": (f"new {typ} {{", " = ", "}", " "),
        "go": (f"{typ}{{", ": ", "}", ""),
        "ruby": (f"{typ}.new(", ": ", ")", ""),
        "dart": (f"{typ}(", ": ", ")", ""),
        "elixir": (f"%{typ}{{", ": ", "}", ""),
    }[lang]
    return wrapped(lang, opening, [f"{k}{sep}{v}" for k, v in named.items()], closing, pad)


def literal(lang: str, d: model.Domain, typ: str, value: object, ns: str) -> str:
    """Return a value of a contract type. `ns` is what a call of the domain is qualified with."""
    typ = model.inner(typ, "optional") or typ
    if isinstance(value, dict):
        name = model.record_name(typ) or typ
        return record(lang, d, name, cast("dict[str, object]", value), ns)
    if isinstance(value, list):
        item = model.inner(typ, "list") or "string"
        opening, closing = LISTS.get(lang, ("[", "]"))
        if lang == "go":
            opening = f"[]{go.go_type(d, item)}{{"
        parts = [literal(lang, d, item, v, ns) for v in cast("list[object]", value)]
        return wrapped(lang, opening, parts, closing)
    return scalar(lang, value)


def argument(lang: str, d: model.Domain, typ: str, value: object, ns: str) -> str:
    """Return one argument of a call: Rust borrows a record, and so does Go when it is a large one."""
    written = literal(lang, d, typ, value, ns)
    borrowed = isinstance(value, dict) and (lang == "rust" or (lang == "go" and go.by_pointer(d, typ)))
    return f"&{written}" if borrowed else written


def go_variables(d: model.Domain, typ: str, value: object, ns: str) -> list[str]:
    """Return a variable for each optional field given in a Go record: it is a pointer, and a literal has no address."""
    name = model.record_name(typ)
    if name is None or not isinstance(value, dict):
        return []
    lines: list[str] = []
    for key, given in cast("dict[str, object]", value).items():
        field = d.types[name][key]
        if model.inner(field, "optional") and isinstance(given, (str, int)):
            written = enum_value("go", key, str(given), ns) if "enum<" in field else scalar("go", given)
            lines.append(f"{names.camel(key)} := {written if isinstance(given, str) else f'int64({written})'}")
    return lines
