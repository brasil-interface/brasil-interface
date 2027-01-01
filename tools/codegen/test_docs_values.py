"""Tests for the values written in the examples of the docs."""

import pytest

from tools.codegen import model
from tools.codegen.langs import _docs_values as values
from tools.codegen.langs import docs


def snippet(lang: str, fn_id: str) -> str:
    """Return the example the docs show for one function and language."""
    d = next(d for d in model.load() if d.id == fn_id.partition(".")[0])
    fn = next(f for f in d.functions if f.id == fn_id)
    return next(s["code"] for s in docs.function_snippets(d, fn, model.cases(d.id)) if s["lang"] == lang)


@pytest.mark.parametrize(
    ("lang", "value", "written"),
    [
        ("php", "a$b", r'"a\$b"'),
        ("dart", "a$b", r'"a\$b"'),
        ("ruby", "a#{b}#c", r'"a\#{b}#c"'),
        ("elixir", "a#{b}", r'"a\#{b}"'),
        ("ts", 'a"$b', r'"a\"$b"'),
        ("python", None, "None"),
        ("java", None, "null"),
        ("python", True, "True"),
        ("rust", False, "false"),
        ("go", 12, "12"),
    ],
)
def test_scalar_is_source_code_of_its_language(lang: str, value: object, written: str) -> None:
    assert values.scalar(lang, value) == written


def test_a_long_call_has_one_argument_on_each_line() -> None:
    parts = ["a" * 50, "b" * 50]
    assert values.wrapped("ts", "f(", ["a", "b"], ")") == "f(a, b)"
    assert values.wrapped("ts", "{", [], "}", " ") == "{}"
    assert values.wrapped("ts", "f(", parts, ")") == f"f(\n  {parts[0]},\n  {parts[1]},\n)"
    # Java and C# take no comma after the last argument; a C# object initializer does.
    assert values.wrapped("java", "f(", parts, ")") == f"f(\n    {parts[0]},\n    {parts[1]}\n)"
    assert values.wrapped("csharp", "f(", parts, ")") == f"f(\n    {parts[0]},\n    {parts[1]}\n)"
    assert values.wrapped("csharp", "new X {", parts, "}").endswith(",\n}")


def test_an_optional_field_is_written_the_way_each_language_holds_it() -> None:
    assert values.java_field("Other", "optional<int>", "2") == "Optional.of(2L)"
    assert values.java_field("Other", "optional<string>", None) == "Optional.empty()"
    nullable = min(values.NULLABLE)
    assert values.java_field(nullable, "optional<int>", "2") == "2L"
    assert values.java_field(nullable, "optional<int>", None) == "null"
    assert values.rust_field("optional<string>", '"a"') == 'Some("a".into())'
    assert values.rust_field("list<int>", "&[1]") == "vec![1]"


@pytest.mark.parametrize(
    ("lang", "fn_id", "part"),
    [
        # A caller of apis in Ruby requires the file the gem has.
        ("ruby", "bcbPtax.getRate", 'require "brasil_interface/apis"'),
        # Go: an enum constant has no `Type` in its name, and an optional field is a pointer.
        ("go", "siconfi.getRgf", "statementType := siconfi.StatementSimplified"),
        ("go", "siconfi.getRgf", "StatementType: &statementType"),
        ("go", "siconfi.getRgf", "context.Background()"),
        ("java", "siconfi.getRgf", "Optional.of(StatementType.SIMPLIFIED)"),
        # Some records of C# are made with a constructor and the others by property.
        ("csharp", "siconfi.getRgf", "new RgfQuery("),
        ("csharp", "freight.calculate", "new FreightInput {"),
        ("rust", "freight.calculate", "empty_return_km: None"),
        # The shell would split or expand an argument with no quotes, and `--json` prints an object.
        ("cli", "pixPayment.getPayments", 'get-payments \'{"pix":['),
        ("cli", "cpf.isValid", '# {"returns": true}'),
    ],
)
def test_an_example_is_written_as_a_caller_writes_it(lang: str, fn_id: str, part: str) -> None:
    assert part in snippet(lang, fn_id)


def test_an_example_shows_a_result_and_not_what_an_empty_text_gives() -> None:
    assert '""' not in snippet("cli", "text.capitalize")
