#!/usr/bin/env bash
# Install released packages from the public registries, the way a user would, and make one real call.
#
# Usage: install_check.sh <ts|python|rust|java|csharp|php|ruby|dart|elixir|go|cli> <version> <package id>...
# The ids are those of scripts/release_guard.py. Run it in the language's Nix shell (nix develop .#ts), or for cli on a
# plain Linux, macOS or Windows machine. It works in a new temporary folder and never reads the repo's packages.
# A core package must validate a CPF; an apis package must load and refuse a bad argument or name its function, so no
# check depends on a third party's live API.
set -euo pipefail

lang=$1 version=$2
shift 2
ids=" $* "
has() { [[ "$ids" == *" $1 "* ]]; }
dir=$(mktemp -d)
trap 'chmod -R u+w "$dir" 2> /dev/null || true; rm -rf "$dir"' EXIT
cd "$dir"
export HOME="$dir/home"
mkdir "$HOME"
cpf=172.868.097-25

# A registry can answer from a stale cache for some minutes after a release, so an install gets five tries.
retry() {
  local try
  for try in 1 2 3 4 5; do
    "$@" && return
    [ "$try" = 5 ] || sleep "${RETRY_SECONDS:-60}"
  done
  echo "::error::failed five times: $*"
  return 1
}

expect_true() {
  local out
  out=$("$@")
  [ "$out" = true ] || { echo "::error::expected true, got: $out"; exit 1; }
}

case "$lang" in
  ts)
    npm init -y > /dev/null
    npm pkg set type=module
    if has ts; then
      retry npm install --no-audit --no-fund --prefer-online "@brasil-interface/core@$version"
      echo "import { cpf } from '@brasil-interface/core'; console.log(cpf.isValid('$cpf'));" > core.js
      expect_true node core.js
    fi
    if has ts-apis; then
      retry npm install --no-audit --no-fund --prefer-online "@brasil-interface/apis@$version"
      echo "import { ibge } from '@brasil-interface/apis'; console.log(typeof ibge.listStates === 'function');" > apis.js
      expect_true node apis.js
    fi
    ;;
  python)
    uv venv -q
    if has python; then
      retry uv pip install -q --refresh "brasil-interface==$version"
      expect_true uv run --no-project python -c "from brasil_interface import cpf; print(str(cpf.is_valid('$cpf')).lower())"
    fi
    if has python-apis; then
      retry uv pip install -q --refresh "brasil-interface-apis==$version"
      expect_true uv run --no-project python -c "from brasil_interface_apis import ibge; print(str(callable(ibge.list_states)).lower())"
    fi
    ;;
  rust)
    cargo init -q --name check .
    echo 'fn main() {' > src/main.rs
    if has rust-core; then
      retry cargo add -q "brasil_interface@=$version"
      echo "    assert!(brasil_interface::cpf::is_valid(\"$cpf\"));" >> src/main.rs
    fi
    if has rust-apis; then
      retry cargo add -q "brasil_interface_apis@=$version"
      echo '    let _ = brasil_interface_apis::ibge::list_states;' >> src/main.rs
    fi
    printf '    println!("true");\n}\n' >> src/main.rs
    expect_true cargo run -q
    ;;
  java)
    mkdir -p src/main/java
    deps='' body=''
    dep() { echo "<dependency><groupId>br.com.brasil-interface</groupId><artifactId>$1</artifactId><version>$version</version></dependency>"; }
    if has java; then
      deps+=$(dep core)
      body+="if (!br.com.brasilinterface.Cpf.isValid(\"$cpf\")) throw new AssertionError();"
    fi
    if has java-apis; then
      deps+=$(dep apis)
      body+='java.util.concurrent.Callable<?> call = br.com.brasilinterface.apis.Ibge::listStates;'
    fi
    cat > pom.xml <<XML
<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion>
<groupId>check</groupId><artifactId>check</artifactId><version>1</version>
<properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
<dependencies>$deps</dependencies></project>
XML
    echo "public class Check { public static void main(String[] a) throws Exception { $body System.out.println(true); } }" > src/main/java/Check.java
    retry mvn -q -B -ntp -U -Dmaven.repo.local="$dir/m2" compile
    expect_true java -cp "target/classes:$(find "$dir/m2/br" -name '*.jar' | paste -sd:)" Check
    ;;
  csharp)
    # A host's DOTNET_ROOT can point at another SDK (packages/csharp/Makefile unsets it too).
    unset DOTNET_ROOT
    export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
    dotnet new console -o . --name check > /dev/null
    : > Program.cs
    if has csharp; then
      retry dotnet add package BrasilInterface --version "[$version]" > /dev/null
      echo "if (!BrasilInterface.Cpf.IsValid(\"$cpf\")) return 1;" >> Program.cs
    fi
    if has csharp-apis; then
      retry dotnet add package BrasilInterface.Apis --version "[$version]" > /dev/null
      echo 'if (typeof(BrasilInterface.Apis.Ibge).GetMethod("ListStatesAsync", System.Type.EmptyTypes) is null) return 1;' >> Program.cs
    fi
    printf 'System.Console.WriteLine("true");\nreturn 0;\n' >> Program.cs
    expect_true dotnet run
    ;;
  php)
    echo '{}' > composer.json
    echo '<?php require "vendor/autoload.php"; $ok = true;' > check.php
    if has php; then
      retry composer require -q --no-interaction "brasil-interface/core:$version"
      echo "\$ok = \$ok && BrasilInterface\\Cpf::isValid('$cpf');" >> check.php
    fi
    if has php-apis; then
      retry composer require -q --no-interaction "brasil-interface/apis:$version"
      echo '$ok = $ok && is_callable([BrasilInterface\Apis\Ibge::class, "listStates"]);' >> check.php
    fi
    echo 'echo $ok ? "true" : "false";' >> check.php
    expect_true php check.php
    ;;
  ruby)
    export GEM_HOME="$dir/gems" GEM_PATH="$dir/gems"
    if has ruby; then
      retry gem install --no-document brasil_interface --version "$version"
      expect_true ruby -e "gem 'brasil_interface', '$version'; require 'brasil_interface'; puts BrasilInterface::Cpf.valid?('$cpf')"
    fi
    if has ruby-apis; then
      retry gem install --no-document brasil_interface-apis --version "$version"
      expect_true ruby -e "gem 'brasil_interface-apis', '$version'; require 'brasil_interface/apis'; puts BrasilInterface::Ibge.respond_to?(:list_states)"
    fi
    ;;
  dart)
    export PUB_CACHE="$dir/pub"
    printf 'name: check\nenvironment:\n  sdk: ^3.14.0\n' > pubspec.yaml
    mkdir bin
    imports='' body='var ok = true;'
    if has dart; then
      retry dart pub add "brasil_interface:$version"
      imports+="import 'package:brasil_interface/cpf.dart' as cpf;"
      body+="ok = ok && cpf.isValid('$cpf');"
    fi
    if has dart-apis; then
      retry dart pub add "brasil_interface_apis:$version"
      imports+="import 'package:brasil_interface_apis/ibge.dart' as ibge;"
      body+='ok = ok && (ibge.listStates as Object) is Function;'
    fi
    echo "$imports void main() { $body print(ok); }" > bin/check.dart
    dart compile exe bin/check.dart -o check > /dev/null
    expect_true ./check
    ;;
  elixir)
    export MIX_HOME="$dir/mix" HEX_HOME="$dir/hex" MIX_ENV=prod
    mix local.hex --force > /dev/null
    mix local.rebar --force > /dev/null
    deps='' body='true'
    if has elixir; then
      deps+="{:brasil_interface, \"== $version\"},"
      body+=" and BrasilInterface.Cpf.valid?(\"$cpf\")"
    fi
    if has elixir-apis; then
      deps+="{:brasil_interface_apis, \"== $version\"},"
      body+=' and Code.ensure_loaded?(BrasilInterface.Ibge) and function_exported?(BrasilInterface.Ibge, :list_states, 0)'
    fi
    cat > mix.exs <<EXS
defmodule Check.MixProject do
  use Mix.Project
  def project, do: [app: :check, version: "0.0.1", deps: [${deps%,}]]
  def application, do: [extra_applications: [:logger]]
end
EXS
    retry mix deps.get
    mix compile
    expect_true mix run --no-compile -e "IO.puts($body)"
    ;;
  go)
    export GOPATH="$dir/go" GOCACHE="$dir/gocache" GOFLAGS=-modcacherw GOTOOLCHAIN=local
    module=github.com/brasil-interface/brasil-interface/packages/go/brasilinterface
    go mod init check
    imports='' body=''
    if has go; then
      retry go get "$module@v$version"
      imports+="import \"$module/cpf\";"
      body+="if !cpf.IsValid(\"$cpf\") { panic(\"cpf\") };"
    fi
    if has go-apis; then
      retry go get "$module-apis@v$version"
      imports+="import \"$module-apis/ibge\";"
      body+='_ = ibge.ListStates;'
    fi
    echo "package main; $imports func main() { $body println2() }" > main.go
    printf 'package main\n\nimport "fmt"\n\nfunc println2() { fmt.Println("true") }\n' > print.go
    expect_true go run .
    ;;
  cli)
    raw=https://raw.githubusercontent.com/brasil-interface/brasil-interface/main/release/cli
    release=https://github.com/brasil-interface/brasil-interface/releases/download/rust-cli-v$version
    # brasili has no version flag, so the version is proven by bytes: the installed binary must be the one in this
    # version's release archive, which must match the release's SHA256SUMS.
    from_release() {
      local archive=$1 installed=$2 exe
      exe=$(basename "$installed")
      mkdir release
      (
        cd release
        curl -fsSL --remote-name-all "$release/SHA256SUMS" "$release/$archive"
        grep -F "  $archive" SHA256SUMS | sha256sum -c -
        case "$archive" in *.zip) 7z x -y "$archive" "$exe" > /dev/null ;; *) tar -xzf "$archive" "$exe" ;; esac
      )
      cmp "release/$exe" "$installed"
    }
    case "$(uname -s)" in
      Linux)
        curl -fsSL "$raw/install.sh" > install.sh
        BRASILI_INSTALL_DIR="$dir/bin" retry sh install.sh "$version"
        from_release "brasili-$(uname -m)-unknown-linux-musl.tar.gz" "$dir/bin/brasili"
        expect_true "$dir/bin/brasili" cpf is-valid "$cpf"
        npm init -y > /dev/null
        retry npm install --no-audit --no-fund --prefer-online "@brasil-interface/brasili@$version"
        # The wrapper only starts the platform package's binary, so both versions count.
        for name in brasili "brasili-$(node -p 'process.platform + "-" + process.arch')"; do
          expect_true node -p "require('./node_modules/@brasil-interface/$name/package.json').version === '$version'"
        done
        expect_true npx --no-install brasili cpf is-valid "$cpf"
        ;;
      Darwin)
        # Homebrew needs the real HOME, and it installs outside it anyway.
        HOME=$(dscl . -read "/Users/$(id -un)" NFSHomeDirectory | cut -d' ' -f2)
        export HOME HOMEBREW_NO_ANALYTICS=1
        retry brew install brasil-interface/tap/brasili
        # The formula names the release archive of its version and its SHA-256, which brew checks.
        brew list --versions brasili | grep -Fx "brasili $version"
        expect_true "$(brew --prefix brasili)/bin/brasili" cpf is-valid "$cpf"
        ;;
      *)
        curl -fsSL "$raw/install.ps1" > install.ps1
        BRASILI_VERSION=$version BRASILI_INSTALL_DIR=$(cygpath -w "$dir/bin") \
          retry powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1
        from_release brasili-x86_64-pc-windows-msvc.zip "$dir/bin/brasili.exe"
        expect_true "$dir/bin/brasili.exe" cpf is-valid "$cpf"
        ;;
    esac
    ;;
  *)
    echo "unknown language $lang" >&2
    exit 2
    ;;
esac
echo "$lang $version: installed and called$ids"
