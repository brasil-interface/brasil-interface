"""Record side of the Java backend: the methods that build an input record from its JSON object."""

from tools.codegen import model, names
from tools.codegen.langs._java_tables import IND, WIDTH


def wrapped(head: str, rest: str) -> list[str]:
    """Return one line of code, cut after its head when it is over 100 columns, as google-java-format does."""
    if len(head + rest) <= WIDTH:
        return [head + rest]
    indent = " " * (len(head) - len(head.lstrip()) + 4)
    return [head, indent + rest.lstrip()]


# The input records whose fields are `@Nullable`, not `Optional`, and whether a required one is too: null reaches it.
NULLABLE = {"HomeLoanRatesQuery": True, "DailyRatesQuery": True, "DatasetSearchQuery": False}


def record_input(d: model.Domain, name: str) -> list[str]:
    """Return the method that builds one record from the JSON object of an argument."""
    rule, cls = model.record_rule(d, name), names.module("java", d.id)
    args: list[str] = []
    for k, t in d.types[name].items():
        opt, field_rule = model.inner(t, "optional"), model.record_rule(d, name, k)
        if t == "int":
            own = f', "{field_rule}"' if d.package == "apis" else ""  # core reports C-OPT-2
            args.append(f'Adapter.intField(json, fn, "{k}"{own})')
        elif opt is not None and opt.startswith("enum<"):
            args.append(f'Adapter.optionalEnum(json, fn, "{k}", {names.pascal(k)}.class)')
        else:
            null = NULLABLE.get(name, False) if opt is None else name in NULLABLE
            rd = "optionalLong" if opt == "int" else "string" if opt or null else "field"
            args.append(f'Adapter.{rd}(json, fn, "{k}", "{field_rule}"){".orElse(null)" * null}')
    return [
        *wrapped(f"{IND}private static {cls}.{name} {names.camel(name)}(", "String fn, List<?> args, int index) {"),
        *wrapped(f"{IND * 2}var json =", f' Adapter.object(fn, args, index, {cls}.{name}.class, "{rule}");'),
        f"{IND * 2}return new {cls}.{name}(",
        *(f"{IND * 4}{a}{',' if i < len(args) - 1 else ');'}" for i, a in enumerate(args)),
        f"{IND}}}",
        "",
    ]
