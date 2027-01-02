"""Go types of the contract types, for the Go backend."""

from tools.codegen import model, names

SCALARS = {"string": "string", "bool": "bool", "decimal": "string", "date": "string", "uf": "string", "int": "int64"}
# The largest record passed by value: gocritic's hugeParam reports a bigger one.
MAX_VALUE_BYTES = 80


def pkg(d: model.Domain) -> str:
    """Return the Go package name of a domain."""
    return names.lower(d.id)


def go_type(d: model.Domain, t: str) -> str:
    """Return the Go type of a contract type, optional ones aside."""
    if t in SCALARS:
        return SCALARS[t]
    item = model.inner(t, "list")
    if item is not None:
        return f"[]{go_type(d, item)}"
    name = model.record_name(t)
    if name is None:
        msg = f"go backend: no Go type for {t} in {d.id}"
        raise SystemExit(msg)
    # CpfInfo -> Info: the domain prefix is dropped, the package name already says it (C-NAME-1).
    # A record whose stripped name is a function of the same package takes an Info suffix
    # (LicensePlateFormat -> FormatInfo). The full name would stutter under revive: a rule, not an exception.
    short = name.removeprefix(names.pascal(d.id))
    if short in {names.pascal(f.op) for f in d.functions}:
        return f"{pkg(d)}.{short}Info"
    return f"{pkg(d)}.{short}"


def by_pointer(d: model.Domain, t: str) -> bool:
    """Return whether a parameter is a pointer: a record over the size gocritic's hugeParam lets through.

    A required text field is a string (16 bytes), an optional one a pointer (8 bytes).
    """
    name = model.record_name(t)
    if name is None:
        return False
    return (
        sum(8 if f == "int" or model.inner(f, "optional") is not None else 16 for f in d.types[name].values())
        >= MAX_VALUE_BYTES
    )


def param_type(d: model.Domain, t: str) -> str:
    """Return the Go type of a parameter."""
    return f"{'*' if by_pointer(d, t) else ''}{go_type(d, t)}"


def result_types(d: model.Domain, f: model.Function) -> list[str]:
    """Return the Go results: none is a nil pointer when the call can also fail, else a false bool (C-ERR-5)."""
    item = model.inner(f.returns, "optional")
    if item is None:
        return [go_type(d, f.returns), *(["error"] if f.can_fail else [])]
    go = go_type(d, item)
    return [f"*{go}", "error"] if f.can_fail else [go, "bool"]
