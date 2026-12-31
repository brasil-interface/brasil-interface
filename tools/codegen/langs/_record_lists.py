"""Shared helpers for `optional<list<Record>>` input fields in the Dart and PHP backends."""

from tools.codegen import model


def has_record_list(domains: list[model.Domain]) -> bool:
    """Return True if any input record field in `domains` is `optional<list<Record>>`."""
    return any(
        model.record_list_item(t) is not None
        for d in domains
        for r in model.records_in(d, [x["type"] for f in d.functions for x in f.params])
        for t in d.types[r].values()
    )


def dart_record_list_helper() -> list[str]:
    """Return the Dart reader of an optional list of nested records."""
    return [
        "/// Optional list field [key] of a record argument of [fn].",
        "List<T>? readFieldList<T>(",
        "  Map<String, Object?> r,",
        "  String key,",
        "  String fn,",
        "  T Function(Object?) item,",
        "  String rule,",
        ") {",
        "  final value = r[key];",
        "  if (value == null) return null;",
        "  if (value is List<Object?>) return [for (final x in value) item(x)];",
        "  throw badArgument(fn, key, rule, 'bad $key');",
        "}",
        "",
    ]


def php_record_list_reader(error: str) -> list[str]:
    """Return the PHP reader of an optional list of nested records."""
    return [
        "    /**",
        "     * @template T",
        "     * @param array<mixed> $given",
        "     * @param \\Closure(mixed): T $reader",
        "     * @return list<T>|null",
        "     */",
        (
            "    public static function optionalRecordList("
            "string $fn, array $given, string $name, string $rule, \\Closure $reader): ?array"
        ),
        "    {",
        "        $value = $given[$name] ?? null;",
        "        if ($value === null) {",
        "            return null;",
        "        }",
        "        if (!\\is_array($value) || !\\array_is_list($value)) {",
        f'            throw {error}($fn, $name, $rule, "bad {{$name}}");',
        "        }",
        "        $out = [];",
        "        foreach ($value as $item) {",
        "            $out[] = $reader($item);",
        "        }",
        "",
        "        return $out;",
        "    }",
        "",
    ]
