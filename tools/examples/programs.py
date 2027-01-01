"""The program that runs the examples of one language.

Each program prints a line for each example: its function, a tab, and what it gave, or `ERROR` and why. A core example
runs. A call of `apis` never reaches a public service: a compiled language only compiles it, and an interpreted one runs
it with a network that always fails, and prints `network`. The imports of every example are in one file, so an import
missing from one example is not seen when another has it.
"""

import json
from collections.abc import Callable
from pathlib import Path
from typing import NamedTuple


class Example(NamedTuple):
    """One example of the docs: its imports, the lines of its call, and the result the docs show."""

    fn: str
    imports: str
    call: str
    expect: object

    @property
    def before(self) -> str:
        """The lines before the call."""
        return self.call[: self._start]

    @property
    def expr(self) -> str:
        """The call alone, with no semicolon."""
        return self.call[self._start :].removesuffix(";")

    @property
    def _start(self) -> int:
        """Where the call starts: only Go sets variables before it."""
        lines = self.call.split("\n")
        count = 0
        while " := " in lines[count]:
            count += 1
        return sum(len(line) + 1 for line in lines[:count])


class Program(NamedTuple):
    """A source file, where it goes, and the command that runs it. `{file}` and `{dir}` are its path and its folder."""

    name: str
    source: str
    command: str
    # The folder the file must be in, from the unit's folder; a new temporary one when it is None.
    place: str | None = None
    extra: tuple[tuple[str, str], ...] = ()


def lines(examples: list[Example], template: str) -> str:
    """Return the template once for each example. `@FN@`, `@BEFORE@` and `@CALL@` are its parts."""
    return "\n".join(
        template.replace("@FN@", e.fn)
        .replace("@TEXT@", json.dumps(f"{e.imports}\n{e.call}", ensure_ascii=False))
        .replace("@BEFORE@", e.before)
        .replace("@CALL@", e.expr)
        for e in examples
    )


def imports(examples: list[Example]) -> str:
    """Return every import once, in order."""
    return "\n".join(dict.fromkeys(line for e in examples for line in e.imports.split("\n")))


def ts(examples: list[Example], _unit: Path, package: str) -> Program:
    """Return the TypeScript program. It is in dist/, inside the package, so the package's own name resolves."""
    call = "run('@FN@', async () => @CALL@);"
    body = lines(examples, call if package == "apis" else f"await {call}")
    show = "typeof v === 'object' ? 'object' : v"
    run = (
        "const run = async (fn: string, call: () => unknown) => {\n"
        f"  try {{ const v = await call(); console.log(`${{fn}}\\t${{{show}}}`); }}\n"
        "  catch (e) { console.log(`${fn}\\tERROR ${e}`); }\n};\n"
    )
    folder = "apis/dist" if package == "apis" else "dist"
    tsc = "node_modules/.bin/tsc --ignoreConfig --noEmit --strict --target esnext --module nodenext --types node"
    source = f"{imports(examples)}\n{run}{body if package == 'core' else f'export const all = () => {{ {body} }};'}\n"
    return Program("docs-examples.ts", source, f"{tsc} --skipLibCheck {{file}} && node {{file}}", folder)


def python(examples: list[Example], _unit: Path, package: str) -> Program:
    """Return the Python program."""
    source = (
        "import socket, time\n"
        "def refuse(*_): raise OSError('no network in this check')\n"
        "socket.getaddrinfo = refuse\ntime.sleep = lambda _: None\n"
        f"{imports(examples)}\n"
        "def run(fn, call):\n"
        "    try: print(fn, call(), sep='\\t')\n"
        "    except Exception as e:\n"
        "        print(fn, 'network' if getattr(e, 'kind', '') == 'network' else f'ERROR {e!r}', sep='\\t')\n"
        + lines(examples, "run('@FN@', lambda: @CALL@)")
    )
    return Program(
        "examples.py", source, f"cd {'apis' if package == 'apis' else '.'} && uv run --locked python {{file}}"
    )


def java(examples: list[Example], _unit: Path, package: str) -> Program:
    """Return the Java program."""
    body = lines(examples, '    run("@FN@", () -> @CALL@);')
    source = f"""{imports(examples)}
class Examples {{
  interface Call {{ Object get() throws Exception; }}
  static void run(String fn, Call call) {{
    try {{ System.out.println(fn + "\\t" + call.get()); }}
    catch (Exception | Error e) {{ System.out.println(fn + "\\tERROR " + e); }}
  }}
  public static void main(String[] args) {{ {"if (args.length == 0) return;" if package == "apis" else ""}
{body}
  }}
}}
"""
    classes = "apis/target/classes" if package == "apis" else "target/classes"
    return Program("Examples.java", source, f"java -cp {classes} {{file}}")


def php(examples: list[Example], unit: Path, package: str) -> Program:
    """Return the PHP program. A call of apis gets an error from a fake transport."""
    autoload = unit / ("apis/vendor/autoload.php" if package == "apis" else "vendor/autoload.php")
    internal = "\\BrasilInterface\\Apis\\Internal"
    fake = (
        f"{internal}\\Http::$transport = fn() => new {internal}\\Reply(501, '', null);\n" if package == "apis" else ""
    )
    failure = "\\BrasilInterface\\Apis\\BrasilInterfaceApiException $e"
    source = (
        f"<?php\n{imports(examples)}\nrequire '{autoload}';\n{fake}"
        "function run(string $fn, Closure $call): void {\n"
        "  try { $v = $call(); $v = $v instanceof BackedEnum ? $v->value : $v;\n"
        '    echo $fn, "\\t", is_scalar($v) ? (is_string($v) ? $v : var_export($v, true)) : gettype($v), "\\n"; }\n'
        f"  catch ({failure}) {{ $kind = $e->kind->value; $sent = $kind === 'upstream';\n"
        '    echo $fn, "\\t", $sent ? "network" : "ERROR $kind {$e->getMessage()}", "\\n"; }\n'
        '  catch (Throwable $e) { echo $fn, "\\tERROR ", $e->getMessage(), "\\n"; }\n}\n'
        + lines(examples, "run('@FN@', fn() => @CALL@);")
    )
    return Program("examples.php", source, "php {file}")


def csharp(examples: list[Example], unit: Path, package: str) -> Program:
    """Return the C# program and its project."""
    path = (
        "apis/src/BrasilInterface.Apis/BrasilInterface.Apis.csproj"
        if package == "apis"
        else "src/BrasilInterface/BrasilInterface.csproj"
    )
    body = lines(examples, 'await Run("@FN@", async () => @CALL@);')
    source = f"""{imports(examples)}
{"if (args.Length == 0) return;" if package == "apis" else ""}
{body}
static async Task Run<T>(string fn, Func<Task<T>> call)
{{
    try {{ Console.WriteLine($"{{fn}}\\t{{await call()}}"); }}
    catch (Exception e) {{ Console.WriteLine($"{{fn}}\\tERROR {{e.Message}}"); }}
}}
"""
    project = f"""<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>
  <ItemGroup><ProjectReference Include="{unit / path}" /></ItemGroup>
</Project>
"""
    run = "env -u DOTNET_ROOT dotnet run -c Release --project {dir}/examples.csproj"
    return Program("Program.cs", source, run, extra=(("examples.csproj", project),))


def go(examples: list[Example], unit: Path, package: str) -> Program:
    """Return the Go program and its module, which reads the package from its folder."""
    folder = unit.parent / ("brasilinterface-apis" if package == "apis" else "brasilinterface")
    module = f"github.com/brasil-interface/brasil-interface/packages/go/{folder.name}"
    paths = sorted(
        {f'"{part}"' for e in examples for part in e.imports.split('"')[1::2]} | {'"fmt"', '"os"', '"reflect"'}
    )
    body = lines(examples, '\tfunc() {\n@BEFORE@\n\t\tshow("@FN@")(@CALL@)\n\t}()')
    source = f"""package main

import (
{chr(10).join(paths)}
)

func show(fn string) func(...any) {{
	return func(got ...any) {{
		if err, bad := got[len(got)-1].(error); bad {{
			fmt.Printf("%s\\tERROR %v\\n", fn, err)
			return
		}}
		value := reflect.ValueOf(got[0])
		if value.Kind() == reflect.Pointer && !value.IsNil() {{
			value = value.Elem()
		}}
		fmt.Printf("%s\\t%v\\n", fn, value)
	}}
}}

func main() {{
	{"if len(os.Args) == 1 {{ return }}" if package == "apis" else "_ = os.Args"}
{body}
}}
""".replace("{{ return }}", "{ return }")
    mod = f"module examples\n\ngo 1.24\n\nrequire {module} v0.0.0\n\nreplace {module} => {folder}\n"
    return Program("main.go", source, "cd {dir} && GOFLAGS=-mod=mod go run .", extra=(("go.mod", mod),))


def rust(examples: list[Example], _unit: Path, package: str) -> Program:
    """Return the Rust program: an example of the crate, so that it uses the crate's own build."""
    body = lines(examples, '    show("@FN@", &(@CALL@));')
    source = f"""{imports(examples)}
fn show(name: &str, got: &dyn std::fmt::Debug) {{ println!("{{name}}\\t{{got:?}}"); }}
fn main() {{
    {"if std::env::args().len() == 1 { return; }" if package == "apis" else ""}
{body}
}}
"""
    crate = "brasil_interface_apis" if package == "apis" else "brasil_interface"
    return Program(
        "docs_examples.rs", source, f"cargo run -q -p {crate} --example docs_examples", f"{package}/examples"
    )


def ruby(examples: list[Example], unit: Path, _package: str) -> Program:
    """Return the Ruby program."""
    source = (
        f"require 'net/http'\n{imports(examples)}\n"
        "class << Net::HTTP; def start(*) = raise(SocketError, 'no network in this check'); end\n"
        "module Kernel; def sleep(*) = 0; end\n"
        'def run(name, code)\n  puts "#{name}\\t#{eval(code)}"\n'
        "rescue StandardError, ScriptError => e\n"
        "  refused = e.respond_to?(:kind) && e.kind.to_s == 'network'\n"
        '  puts "#{name}\\t#{refused ? \'network\' : "ERROR #{e.inspect}"}"\nend\n'
        + lines(examples, "run('@FN@', <<~'EXAMPLE')\n@CALL@\nEXAMPLE")
    )
    paths = f"-I {unit}/lib -I {unit}/apis/lib"
    return Program("examples.rb", source, f"bundle exec ruby {paths} {{file}}")


def dart(examples: list[Example], _unit: Path, package: str) -> Program:
    """Return the Dart program."""
    body = lines(examples, "  run('@FN@', () => @CALL@);")
    source = f"""{imports(examples)}
void run(String fn, Object? Function() call) {{
  try {{ print('$fn\\t${{call()}}'); }} catch (e) {{ print('$fn\\tERROR $e'); }}
}}
void main(List<String> args) {{
  {"if (args.isEmpty) return;" if package == "apis" else ""}
{body}
}}
"""
    config = "apis/.dart_tool/package_config.json" if package == "apis" else ".dart_tool/package_config.json"
    return Program("examples.dart", source, f"dart --packages={config} {{file}}")


def elixir(examples: list[Example], _unit: Path, package: str) -> Program:
    """Return the Elixir program. A call of apis is only compiled, and a warning is an error: a wrong name is one."""
    template = 'Examples.run("@FN@", @TEXT@)'
    act = (
        'Code.compile_string("defmodule Example do\\ndef call do\\n#{code}\\nend\\nend")'
        if package == "apis"
        else "Code.eval_string(code) |> elem(0)"
    )
    source = f"""Code.compiler_options(ignore_module_conflict: true)
defmodule Examples do
  def run(fun, code) do
    {{result, problems}} = Code.with_diagnostics(fn ->
      try do
        {act}
      rescue
        e -> {{:error, Exception.message(e)}}
      end
    end)
    case {{result, problems}} do
      {{{{:error, why}}, _}} -> IO.puts("#{{fun}}\\tERROR #{{inspect(why)}}")
      {{_, [first | _]}} -> IO.puts("#{{fun}}\\tERROR #{{inspect(first.message)}}")
      {{{{:ok, value}}, _}} -> show(fun, value)
      {{value, _}} -> show(fun, value)
    end
  end
  defp show(fun, value) when is_binary(value), do: IO.puts("#{{fun}}\\t#{{value}}")
  defp show(fun, value), do: IO.puts("#{{fun}}\\t#{{inspect(value)}}")
end
{lines(examples, template)}
"""
    return Program("examples.exs", source, f"cd {'apis' if package == 'apis' else '.'} && mix run {{file}}")


def cli(examples: list[Example], _unit: Path, package: str) -> Program:
    """Return the shell program. Only core commands run: a command that calls an API would reach it."""
    run = 'if got=$(@CALL@ 2>&1); then printf "%s\\t%s\\n" @FN@ "$got"; else printf "%s\\tERROR %s\\n" @FN@ "$got"; fi'
    source = lines([] if package == "apis" else examples, run)
    build = "cargo build -q -p brasili"
    return Program("examples.sh", source, f'{build} && PATH="$PWD/target/debug:$PATH" bash {{file}}')


PROGRAMS: dict[str, Callable[[list[Example], Path, str], Program]] = {
    "ts": ts,
    "python": python,
    "java": java,
    "php": php,
    "csharp": csharp,
    "go": go,
    "rust": rust,
    "ruby": ruby,
    "dart": dart,
    "elixir": elixir,
    "cli": cli,
}
