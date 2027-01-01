"""Snippet generation and example curation helpers for the Starlight docs backend."""

import json
import re
import shlex
from collections.abc import Callable
from typing import Any, Protocol, TypedDict, cast

from tools.codegen import model, names
from tools.codegen.langs._docs_values import argument, go_variables

LANG_SPECS: list[tuple[str, str, str]] = [
    ("ts", "TypeScript", "ts"),
    ("python", "Python", "python"),
    ("java", "Java", "java"),
    ("php", "PHP", "php"),
    ("csharp", "C#", "csharp"),
    ("go", "Go", "go"),
    ("rust", "Rust", "rust"),
    ("ruby", "Ruby", "ruby"),
    ("dart", "Dart", "dart"),
    ("elixir", "Elixir", "elixir"),
    ("cli", "CLI", "bash"),
]

SEPARATOR = {"php": "::", "rust": "::"}
CLIP_AT = 80
CURATED_TARGET = 8
COMMENT_MAX = 56
COMMENT_HEAD = 53
MIN_FALSE_SAMPLES = 3


class Snippet(TypedDict):
    """One idiomatic code tab shown on a function page."""

    lang: str
    label: str
    codeLang: str
    code: str


class ExampleRow(TypedDict):
    """One conformance example rendered in the function reference tables."""

    args: list[str]
    options: str | None
    result: str
    isError: bool
    sourceKind: str
    curated: bool


def js(value: object, *, clip: bool = False) -> str:
    """Return a value as compact JSON; with `clip`, truncate long values."""
    text = json.dumps(value, ensure_ascii=False)
    if clip and len(text) > CLIP_AT:
        return text[:60] + f"… ({len(text)} chars)"
    return text


def pick_sample_case(fn: model.Function, all_cases: list[model.Case]) -> model.Case | None:
    """Pick a short, representative fixed-result case for the 3-line code tabs, one every language can write."""
    own = [c for c in all_cases if c["fn"] == fn.id and "dynamic-only" not in c.get("tags", [])]
    matching = [c for c in own if "returns" in c["expect"]]
    if not matching:
        return None
    if fn.id.startswith("cpf."):
        preferred = [c for c in matching if "172.868.097-25" in json.dumps(c["args"])]
        if preferred:
            return preferred[0]
    plain = [c for c in matching if not c.get("options")]
    pool = plain or matching
    # A false, an empty or a missing result shows a caller what fails, not what the function is for.
    truthy = [c for c in pool if c["expect"].get("returns") not in (False, None, "", [], {})]
    trimmed = [c for c in truthy if not re.search(r'" | "', json.dumps(c["args"], separators=(",", ":")))]
    candidates = trimmed or truthy or pool
    return min(candidates, key=lambda c: len(json.dumps(c["args"], ensure_ascii=False)))


def result_comment(fn: model.Function, sample: model.Case | None, lang: str) -> str:
    """Return a short expected-output comment for a snippet."""
    prefix = "# " if lang in {"python", "elixir", "cli"} else "# => " if lang == "ruby" else "// "
    if sample is None:
        return f"{prefix}test data only" if fn.kind == "generate" else f"{prefix}..."
    returns = sample["expect"].get("returns")
    text = json.dumps({"returns": returns} if lang == "cli" else returns, ensure_ascii=False)
    if len(text) > COMMENT_MAX:
        text = text[:COMMENT_HEAD] + "..."
    return f"{prefix}{text}"


def _import_line(lang: str, d: model.Domain, naming: dict[str, Any], ns: str) -> str:
    """Return the idiomatic import statement for one language."""
    cfg = naming["languages"][lang]
    pkg = cfg["package"][d.package]
    dom = d.id
    lines: dict[str, Callable[[], str]] = {
        "ts": lambda: f'import {{ {ns} }} from "{pkg}";',
        "python": lambda: f"from {pkg} import {names.snake(dom)}",
        "java": lambda: f"import {pkg}.{ns};",
        "php": lambda: f"use {pkg}\\{ns};",
        "csharp": lambda: f"using {pkg};",
        "go": lambda: f'import "{pkg}/{names.lower(dom)}"',
        "rust": lambda: f"use {pkg}::{ns};",
        "ruby": lambda: f'require "{pkg.replace("-", "/")}"',
        "dart": lambda: f"import 'package:{pkg}/{names.snake(dom)}.dart' as {ns};",
        "elixir": lambda: f"alias {ns}",
    }
    return lines[lang]()


def _imports(lang: str, d: model.Domain, naming: dict[str, Any], ns: str, args: list[str]) -> str:
    """Return the import of the domain and of what the arguments name."""
    line = _import_line(lang, d, naming, ns)
    written = ", ".join(args)
    if lang == "java":
        extra = [f"import java.util.{c};" for c in ("List", "Optional") if re.search(rf"\b{c}\.", written)]
        enums = [line.replace(f".{ns};", f".{e};") for e in re.findall(r"\b(\w+)\.[A-Z]{2,}", written)]
        return "\n".join([line, *enums, *extra])
    if lang == "php":
        prefix = line.removesuffix(f"{ns};")
        return "\n".join(
            [line, *(f"{prefix}{a or b};" for a, b in dict.fromkeys(re.findall(r"\bnew (\w+)\(|\b(\w+)::", written)))]
        )
    if lang == "go" and "context." in written:
        return 'import (\n\t"context"\n\n\t' + line.removeprefix("import ") + "\n)"
    return line


def _call_line(lang: str, pkg: str, expr: str, comment: str) -> str:
    """Return the idiomatic call expression with trailing expected-output comment."""
    if lang in {"ts", "csharp"} and pkg == "apis":
        return f"await {expr}; {comment}"
    if lang in {"ts", "java", "php", "csharp", "dart"}:
        return f"{expr}; {comment}"
    return f"{expr}  {comment}"


def _cli_snippet(fn: model.Function, cmd: str, sample: model.Case | None) -> str:
    """Return the CLI snippet with realistic arguments and --json output flag."""
    raw_args = sample["args"] if sample is not None else []
    parts = [cmd]
    for a in raw_args:
        if isinstance(a, list):
            parts.append(shlex.quote(",".join(cast("list[str]", a))))
        else:
            parts.append(shlex.quote(a if isinstance(a, str) else json.dumps(a, ensure_ascii=False)))
    parts.append("--json")
    comment = result_comment(fn, sample, "cli")
    return "\n".join([" ".join(parts), comment])


class CallNameFn(Protocol):
    """Protocol for docs.call_name so mypy/pyright accept keyword-only with_options."""

    def __call__(self, lang: str, d: model.Domain, fn: model.Function, *, with_options: bool = True) -> str: ...


class SnippetCtx(TypedDict):
    """Shared context for rendering the 11 snippets of one function."""

    naming: dict[str, Any]
    call_name_fn: CallNameFn
    ns_fn: Callable[[str, str], str]
    cli_cmd: str


def build_snippets(d: model.Domain, fn: model.Function, all_cases: list[model.Case], ctx: SnippetCtx) -> list[Snippet]:
    """Return 11 idiomatic 3-line snippets (10 languages + CLI) for a function."""
    sample = pick_sample_case(fn, all_cases)
    out: list[Snippet] = []
    for lang, label, code_lang in LANG_SPECS:
        if lang == "cli":
            out.append(
                {"lang": lang, "label": label, "codeLang": code_lang, "code": _cli_snippet(fn, ctx["cli_cmd"], sample)}
            )
            continue
        ns = ctx["ns_fn"](lang, d.id)
        if lang in {"ruby", "elixir"} and not ns.startswith("BrasilInterface"):
            ns = f"BrasilInterface{'::' if lang == 'ruby' else '.'}{ns}"
        qualifier = ns.rsplit(".", maxsplit=1)[-1] if lang == "elixir" else ns
        raw_args = sample["args"] if sample is not None else [f"<{p['name']}>" for p in fn.params]
        types = [p["type"] for p in fn.params]
        fmt_args = [argument(lang, d, t, a, qualifier) for t, a in zip(types, raw_args, strict=False)]
        if d.package == "apis" and lang == "go":
            fmt_args.insert(0, "context.Background()")
        imp = _imports(lang, d, ctx["naming"], ns, fmt_args)
        name = ctx["call_name_fn"](lang, d, fn, with_options=False)
        expr = f"{qualifier}{SEPARATOR.get(lang, '.')}{name}({', '.join(fmt_args)})"
        comment = result_comment(fn, sample, lang)
        call = _call_line(lang, d.package, expr, comment)
        if lang == "go":
            call = "\n".join(
                [*(v for t, a in zip(types, raw_args, strict=False) for v in go_variables(d, t, a, ns)), call]
            )
        out.append({"lang": lang, "label": label, "codeLang": code_lang, "code": f"{imp}\n\n{call}"})
    return out


def _is_readable(row: ExampleRow) -> bool:
    """Return whether an example has short, printable inputs suitable for the default view."""
    joined = " ".join(row["args"])
    return "…" not in joined and not re.search(r"\\u00|\u00a0|\u3000|\ufeff", joined)


def build_examples(all_cases: list[model.Case], fn: model.Function) -> list[ExampleRow]:
    """Build all fixed-result examples for a function and flag 6-8 representative ones as curated."""
    rows: list[ExampleRow] = []
    for case in all_cases:
        if case["fn"] != fn.id:
            continue
        exp = case["expect"]
        if "returns" in exp:
            result = js(exp["returns"])
            is_error = False
        elif "error" in exp:
            result = exp["error"]["kind"]
            is_error = True
        else:
            continue
        rows.append(
            {
                "args": [js(a, clip=True) for a in case["args"]],
                "options": js(given) if (given := case.get("options")) else None,
                "result": result,
                "isError": is_error,
                "sourceKind": case["source"]["kind"],
                "curated": False,
            }
        )
    if len(rows) <= CURATED_TARGET:
        for r in rows:
            r["curated"] = True
        return rows
    _mark_curated(rows)
    return rows


def _pick_distinct(rows: list[ExampleRow], predicate: Callable[[ExampleRow], bool], key: str) -> list[int]:
    """Return indices of readable rows matching predicate with distinct values of `key`."""
    seen: set[str] = set()
    picked: list[int] = []
    for i, r in enumerate(rows):
        val = r["sourceKind"] if key == "sourceKind" else r["result"]
        if predicate(r) and _is_readable(r) and val not in seen:
            seen.add(val)
            picked.append(i)
    return picked


def _mark_curated(rows: list[ExampleRow]) -> None:
    """Flag up to 8 diverse, readable examples in place."""
    picked: list[int] = []
    seen: set[int] = set()

    def take(idx: int) -> None:
        if idx not in seen and len(picked) < CURATED_TARGET:
            seen.add(idx)
            picked.append(idx)

    pos = [i for i, r in enumerate(rows) if not r["isError"] and r["result"] != "false" and _is_readable(r)]
    for i in pos[:MIN_FALSE_SAMPLES]:
        take(i)
    for i in _pick_distinct(rows, lambda r: r["result"] == "false", "sourceKind"):
        take(i)
    for i in _pick_distinct(rows, lambda r: r["isError"], "result"):
        take(i)
    for i in [i for i, r in enumerate(rows) if r["options"] is not None and _is_readable(r)][:1]:
        take(i)
    for i in [i for i, r in enumerate(rows) if _is_readable(r)]:
        take(i)
    for i in range(len(rows)):
        take(i)
    for i in picked:
        rows[i]["curated"] = True
