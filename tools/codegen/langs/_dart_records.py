"""Record-argument readers for the Dart backend (80-column dart format layout)."""

from tools.codegen import model


def seconds_helper() -> list[str]:
    """Return the reader of an option that is a time in seconds."""
    return [
        "/// Option [key], a time in seconds above 0. It is refused here, before the",
        "/// arguments are read (C-NET-2, C-SIG-12).",
        "Duration readSeconds(Options o, String key, int fallback) {",
        "  final seconds = o.read(key, fallback);",
        "  if (seconds > 0) return Duration(seconds: seconds);",
        "  throw badArgument(o.fn, key, 'C-NET-2', '$key must be above 0');",
        "}",
        "",
    ]


def record_helpers(*, with_enum: bool = False) -> list[str]:
    """Return the readers of a record argument and its fields."""
    out = [
        "/// The record argument [name] of [fn]. One that is not an object breaks [rule].",
        "Map<String, Object?> readRecord(",
        "  Object? value,",
        "  String fn,",
        "  String name,",
        "  String rule,",
        ") => value is Map<String, Object?>",
        "    ? value",
        "    : throw badArgument(fn, name, rule, 'not an object');",
        "",
        "/// Field [key] of a record argument of [fn]. One that is not a [T] breaks",
        "/// [rule]: missing or null when it is required, or not text. A whole number",
        "/// written `2.0` is an int (DEC-336).",
        "T readField<T>(Map<String, Object?> r, String key, String fn, String rule) {",
        "  final raw = r[key];",
        "  final value = raw is double ? readInt(raw) : raw;",
        "  if (value is T) return value;",
        "  throw badArgument(fn, key, rule, 'bad $key');",
        "}",
        "",
    ]
    if with_enum:
        out += [
            "/// Optional enum field [key] of a record argument of [fn].",
            "E? readEnum<E extends Enum>(",
            "  Map<String, Object?> r,",
            "  String key,",
            "  String fn,",
            "  List<E> values,",
            "  String rule,",
            ") {",
            "  final value = r[key];",
            "  if (value == null) return null;",
            "  if (value is String) {",
            "    for (final v in values) {",
            "      if (v.name == value) return v;",
            "    }",
            "  }",
            "  throw badArgument(fn, key, rule, 'bad $key');",
            "}",
            "",
        ]
    return out


def has_enum_record(domains: list[model.Domain]) -> bool:
    """Return whether any domain's record argument has an optional enum field."""
    return any(
        (opt := model.inner(t, "optional")) is not None and opt.startswith("enum<")
        for d in domains
        for r in model.records_in(d, [x["type"] for f in d.functions for x in f.params])
        for t in d.types[r].values()
    )
