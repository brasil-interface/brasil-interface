"""The docs' examples of the `crypto` package, which are whole programs in tools/examples/files/<domain>/.

A domain with no contract has no generated example: its page shows these files, and this runs the same files. They read
their input from files, which are invented here, and use no network. Each program prints one line.
"""

import json
from collections.abc import Callable
from pathlib import Path

from tools.codegen import model
from tools.examples.programs import Program

# Plain .txt, so that no linter of this folder reads them as its own code.
EXAMPLES = model.ROOT / "tools/examples/files"


def certificate() -> dict[str, str]:
    """Return an invented certificate for signing, and the invented CA that issued it."""
    cases = json.loads((model.ROOT / "spec/cases/icpCertificate.json").read_text(encoding="utf-8"))["cases"]
    case = next(c for c in cases if c["id"] == "icpCertificate.inspect.signing_without_extended_key_usage")
    return {"certificate.pem": case["args"][0], "intermediate.pem": case["options"]["intermediatesPem"][0]}


# For each domain: the files its examples read, and the line they print. An invented certificate never reaches a root of
# ICP-Brasil, so the answer is always a refusal.
DOMAINS: dict[str, tuple[Callable[[], dict[str, str]], str]] = {
    "icpCertificate": (certificate, "eCPF invalid unknown_root"),
}


def python(source: str, _unit: Path) -> Program:
    """Return the Python program."""
    return Program(
        "example.py", source, 'project="$PWD/crypto"; cd {dir} && uv run --locked --project "$project" {file}'
    )


def ruby(source: str, unit: Path) -> Program:
    """Return the Ruby program."""
    return Program("example.rb", source, f"cd {{dir}} && ruby -I {unit}/crypto/lib {{file}}")


def elixir(source: str, _unit: Path) -> Program:
    """Return the Elixir program."""
    return Program("example.exs", source, """cd crypto && mix run -e 'File.cd!("{dir}"); Code.eval_file("{file}")'""")


def go(source: str, unit: Path) -> Program:
    """Return the Go program and its module, which reads the package from its folder."""
    folder = unit.parent / "brasilinterface-crypto"
    module = f"github.com/brasil-interface/brasil-interface/packages/go/{folder.name}"
    mod = f"module example\n\ngo 1.24\n\nrequire {module} v0.0.0\n\nreplace {module} => {folder}\n"
    return Program("main.go", source, "cd {dir} && GOFLAGS=-mod=mod go run .", extra=(("go.mod", mod),))


def java(source: str, unit: Path) -> Program:
    """Return the Java program."""
    plugin = "org.apache.maven.plugins:maven-dependency-plugin:3.8.1:build-classpath"
    command = (
        f"mvn -q -B -f crypto/pom.xml {plugin} -Dmdep.outputFile={{dir}}/classpath && "
        f'cd {{dir}} && java -cp "{unit}/crypto/target/classes:$(cat classpath)" {{file}}'
    )
    return Program("Example.java", source, command)


def csharp(source: str, unit: Path) -> Program:
    """Return the C# program and its project."""
    project = f"""<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>
  <ItemGroup>
    <ProjectReference Include="{unit}/crypto/src/BrasilInterface.Crypto/BrasilInterface.Crypto.csproj" />
  </ItemGroup>
</Project>
"""
    command = "cd {dir} && env -u DOTNET_ROOT dotnet run -c Release --project example.csproj"
    return Program("Program.cs", source, command, extra=(("example.csproj", project),))


def rust(source: str, _unit: Path) -> Program:
    """Return the Rust program: an example of the crate, so that it uses the crate's own build."""
    command = (
        "cd crypto && cargo build -q --features vendored --example docs_example && "
        'target="$PWD/target/debug/examples/docs_example"; cd examples && "$target"'
    )
    return Program("docs_example.rs", source, command, "crypto/examples")


PROGRAMS: dict[str, Callable[[str, Path], Program]] = {
    "python": python,
    "java": java,
    "csharp": csharp,
    "go": go,
    "rust": rust,
    "ruby": ruby,
    "elixir": elixir,
}


def programs(lang: str, unit: Path) -> list[tuple[str, Program, str]]:
    """Return each example in one language: its domain, its program with the files it reads, and the line it prints."""
    out: list[tuple[str, Program, str]] = []
    for domain, (files, line) in DOMAINS.items():
        path = EXAMPLES / domain / f"{lang}.txt"
        if path.exists():
            program = PROGRAMS[lang](path.read_text(encoding="utf-8"), unit)
            out.append((domain, program._replace(extra=(*program.extra, *files().items())), line))
    return out
