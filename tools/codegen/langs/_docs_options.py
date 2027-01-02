"""How an option is written in a Go and a Java call, for the docs backend."""

from tools.codegen import model, names

CLIENT_KEYS = {"baseUrl", "timeout", "userAgent"}


def go_option(d: model.Domain, fn: model.Function, option: str) -> str:
    """Return the Go constructor of an option.

    A client option is in the root package. Any other is in its own package, and two functions that share its name
    each get their own.
    """
    if d.package == "apis" and option in CLIENT_KEYS:
        return f"brasilinterfaceapis.With{names.pascal(option)}"
    shared = sum(any(o.name == option for o in f.options) for f in d.functions) > 1
    return f"{names.lower(d.id)}.{names.pascal(fn.op) if shared else ''}With{names.pascal(option)}"


def java_options(d: model.Domain, fn: model.Function, keys: list[str], typ: str) -> str:
    """Return the Java builder chain.

    A network call with an option of its own uses its top-level options class, and its client options go in
    clientOptions(...) (C-NET-5).
    """
    if d.package != "apis" or all(o.name in CLIENT_KEYS for o in fn.options):
        return f"{typ}.builder()" + "".join(f".{k}(…)" for k in keys) + ".build()"
    own = [k for o, k in zip(fn.options, keys, strict=True) if o.name not in CLIENT_KEYS]
    client = [k for o, k in zip(fn.options, keys, strict=True) if o.name in CLIENT_KEYS]
    chain = f"{names.pascal(fn.op)}Options.builder()" + "".join(f".{k}(…)" for k in own)
    if client:
        chain += ".clientOptions(ClientOptions.builder()" + "".join(f".{k}(…)" for k in client) + ".build())"
    return chain + ".build()"
