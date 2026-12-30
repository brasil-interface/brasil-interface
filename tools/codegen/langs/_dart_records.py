"""Record-argument readers for the Dart backend (80-column dart format layout)."""

from tools.codegen import model

RECORD_RULES = {
    "RreoQuery": "siconfi.R4",
    "RgfQuery": "siconfi.R5",
    "DcaQuery": "siconfi.R6",
}


def record_helpers(*, with_enum: bool = False) -> list[str]:
    """Return the readers of a record argument and its fields."""
    out = [
        "/// A record argument of [fn]. One that is not an object is `rule`.",
        "Map<String, Object?> readRecord(",
        "  Object? value,",
        "  String fn, [",
        "  String rule = 'pixCode.R34',",
        "]) => value is Map<String, Object?>",
        "    ? value",
        "    : throw badArgument(fn, 'fields', rule, 'not an object');",
        "",
        "/// Field [key] of a record argument of [fn]. Wrong type or missing",
        "/// required is `rule`.",
        "T readField<T>(",
        "  Map<String, Object?> r,",
        "  String key,",
        "  String fn, [",
        "  String rule = 'pixCode.R34',",
        "]) {",
        "  final value = r[key];",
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
