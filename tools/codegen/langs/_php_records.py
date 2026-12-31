"""Extra record field readers for PHP backend: int and optional enum fields."""

from tools.codegen import model


def above_zero(error: str) -> list[str]:
    """Return the check of a time in seconds that is 0 or less: the options come before the arguments (C-SIG-12)."""
    return [
        "            if ($value <= 0) {",
        f'                throw {error}($fn, $name, "C-NET-2", "{{$name}} must be above 0");',
        "            }",
        "",
    ]


def record_extra_readers(ns: str, error_cls: str, types: set[str]) -> list[str]:
    """Return int and optional-enum record field readers when a package's input records use them."""
    error = f"\\{ns}\\{error_cls}::badArgument"
    out: list[str] = []
    if "int" in types:
        out += [
            "    /** @param array<mixed> $given */",
            "    public static function requiredIntField(string $fn, array $given, string $name, string $rule): int",
            "    {",
            "        $value = $given[$name] ?? null;",
            "",
            "        if (is_int($value)) {",
            "            return $value;",
            "        }",
            "",
            f'        throw {error}($fn, $name, $rule, "bad {{$name}}");',
            "    }",
            "",
        ]
    if any((inner := model.inner(t, "optional")) is not None and inner.startswith("enum<") for t in types):
        out += [
            "    /**",
            "     * @template E of \\BackedEnum",
            "     * @param array<mixed> $given",
            "     * @param class-string<E> $enum",
            "     * @return E|null",
            "     */",
            "    public static function optionalEnumField(",
            "        string $fn,",
            "        array $given,",
            "        string $name,",
            "        string $enum,",
            "        string $rule,",
            "    ): ?\\BackedEnum {",
            "        $value = $given[$name] ?? null;",
            "        if ($value === null) {",
            "            return null;",
            "        }",
            "        $case = is_string($value) ? $enum::tryFrom($value) : null;",
            "",
            f'        return $case ?? throw {error}($fn, $name, $rule, "bad {{$name}}");',
            "    }",
            "",
        ]
    return out
