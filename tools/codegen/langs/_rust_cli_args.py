"""Argument side of the Rust CLI backend: the statements that read a call's arguments from its request."""

from tools.codegen import names
from tools.codegen.langs import rust
from tools.codegen.model import Domain, Function, list_rule, record_name, record_rule


def uf_rule(f: Function) -> str:
    """Return the rule of a UF that is not text: the state domain has its own (state.R5), the rest C-NORM-9."""
    return '"state.R5"' if f.domain == "state" else '"C-NORM-9"'


def argument(d: Domain, f: Function, i: int) -> list[str]:
    """Return the statement that reads argument i in the type its function takes, broken where rustfmt breaks it."""
    line = statement(d, f, i)
    if len(f"    {line}") < rust.WIDTH:  # rustfmt breaks an assignment of exactly the width
        return [line]
    head, value = line.split(" = ", 1)
    return [f"{head} =", f"    {value}"]


def statement(d: Domain, f: Function, i: int) -> str:
    """Return the statement that reads argument i, on one line."""
    t, var = f.params[i]["type"], names.snake(f.params[i]["name"])
    if (name := record_name(t)) is not None:
        fields = f'request.record({i}, "{f.params[i]["name"]}", "{record_rule(d, name)}")?'
        return f"let {var} = &{ident(d)}_{names.snake(name)}(&{fields})?;"
    if (rule := list_rule(f.params[i])) is not None:
        return f'let {var} = &request.texts({i}, "{f.params[i]["name"]}", "{rule}")?;'
    if f.params[i]["name"] == "uf":
        return f"let {var} = request.uf({i}, {uf_rule(f)})?;"
    return f"let {var} = request.int({i});" if t == "int" else f"let {var} = request.text({i})?;"


def ident(d: Domain) -> str:
    """Return a domain's module name as an identifier. The apis half of a split domain (DEC-3) has its own."""
    return f"{rust.module_of(d)}_apis" if d.split == "apis" else rust.module_of(d)
