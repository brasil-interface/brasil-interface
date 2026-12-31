"""Record side of the Java backend: the methods that build an input record from its JSON object."""

from tools.codegen import model, names
from tools.codegen.langs._java_tables import IND, WIDTH


def wrapped(head: str, rest: str, inner: str = "") -> list[str]:
    """Return one line of code, cut after its head when it is over 100 columns, as google-java-format does.

    A rest still too long is cut again inside its call, at the indent `inner`.
    """
    if len(head + rest) <= WIDTH:
        return [head + rest]
    line = " " * (len(head) - len(head.lstrip()) + 4) + rest.lstrip()
    if len(line) <= WIDTH or not inner:
        return [head, line]
    name, args = line.split("(", 1)
    return [head, call(name, args.removesuffix(");").split(", "), inner, 1) + ";"]


def call(name: str, args: list[str], indent: str, end: int) -> str:
    """Return a call cut after its `(`: the arguments on one line, or one each when `end` more columns do not fit."""
    line = f"{indent}{', '.join(args)})"
    return f"{name}(\n{line}" if len(line) + end <= WIDTH else f"{name}(\n{indent}" + f",\n{indent}".join(args) + ")"


# The input records whose fields are `@Nullable`, not `Optional`, and whether a required one is too: null reaches it.
NULLABLE = {"HomeLoanRatesQuery": True, "DailyRatesQuery": True, "BndesDatasetSearchQuery": False}


def record_input(d: model.Domain, name: str, *, nested: bool = False) -> list[str]:
    """Return the method that builds one record from the JSON object of an argument, or of a list item (`nested`)."""
    rule, cls = model.record_rule(d, name), names.module("java", d.id)
    args: list[str] = []
    for k, t in d.types[name].items():
        opt, field_rule = model.inner(t, "optional"), model.record_rule(d, name, k)
        if t == "int":
            own = f', "{field_rule}"' if d.package == "apis" else ""  # core reports C-OPT-2
            args.append(f'Adapter.intField(json, fn, "{k}"{own})')
        elif opt is not None and opt.startswith("enum<"):
            args.append(f'Adapter.optionalEnum(json, fn, "{k}", {names.pascal(k)}.class)')
        elif (item := model.record_list_item(t)) is not None:
            parts = ["json", "fn", f'"{k}"', f'"{field_rule}"', f"item -> {names.camel(item)}(fn, item)"]
            args.append(call("Adapter.recordList", parts, IND * 6, 2))
        else:
            null = NULLABLE.get(name, False) if opt is None else name in NULLABLE
            rd = "optionalLong" if opt == "int" else "string" if opt or null else "field"
            args.append(f'Adapter.{rd}(json, fn, "{k}", "{field_rule}"){".orElse(null)" * null}')
    params = "Object value" if nested else "List<?> args, int index"
    source = f'fn, "{model.record_arg(d, name)}", value' if nested else "fn, args, index"
    return [
        *wrapped(f"{IND}private static {cls}.{name} {names.camel(name)}(", f"String fn, {params}) {{"),
        *wrapped(f"{IND * 2}var json =", f' Adapter.object({source}, {cls}.{name}.class, "{rule}");', IND * 6),
        f"{IND * 2}return new {cls}.{name}(",
        *(f"{IND * 4}{a}{',' if i < len(args) - 1 else ');'}" for i, a in enumerate(args)),
        f"{IND}}}",
        "",
    ]
