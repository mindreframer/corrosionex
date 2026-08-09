#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"
export MIX_ENV=test
export RUST_BACKTRACE=1

stage() { printf '\n==> %s\n' "$1"; }

stage "Elixir format"
mix format --check-formatted

stage "Elixir compile"
mix compile --warnings-as-errors

stage "Elixir tests"
mix test

stage "Rust format"
cargo +1.89.0 fmt --manifest-path native/corrosionex_native/Cargo.toml -- --check

stage "Rust check and Clippy"
cargo +1.89.0 check --locked --manifest-path native/corrosionex_native/Cargo.toml
cargo +1.89.0 clippy --locked --manifest-path native/corrosionex_native/Cargo.toml --all-targets -- -D warnings

stage "Rust tests"
cargo +1.89.0 test --locked --manifest-path native/corrosionex_native/Cargo.toml

stage "Embedded Corrosion format and checks"
cargo +1.89.0 fmt --all --manifest-path native/vendor/corrosion/Cargo.toml -- --check
cargo +1.89.0 check --locked --manifest-path native/vendor/corrosion/Cargo.toml -p corro-agent
cargo +1.89.0 clippy --locked --manifest-path native/vendor/corrosion/Cargo.toml -p corro-agent --lib --tests -- -D warnings

stage "Embedded Corrosion core tests"
cargo +1.89.0 test --locked --manifest-path native/vendor/corrosion/Cargo.toml -p corro-agent --test embedded

stage "Source, path, and vendor audits"
scripts/audit_source.sh
scripts/audit_vendor.py
scripts/audit_native.sh

stage "Documentation and package contents"
scripts/package_check.sh

stage "Clean source consumer and Mix release"
scripts/clean_consumer.sh

if [ -f checksum-Elixir.Corrosionex.Native.exs ]; then
  stage "Clean no-Rust precompiled consumer and Mix release"
  scripts/clean_consumer.sh --precompiled
fi

stage "Standalone manifest"
metadata=$(cargo +1.89.0 metadata --locked --no-deps --format-version 1 --manifest-path native/corrosionex_native/Cargo.toml)
printf '%s' "$metadata" | grep -q 'corrosionex_native'
printf '%s' "$metadata" | python3 -c '
import json, os, sys
root = os.path.realpath(os.getcwd())
data = json.load(sys.stdin)
for package in data["packages"]:
    for dependency in package.get("dependencies", []):
        path = dependency.get("path")
        if path and not os.path.realpath(path).startswith(root + os.sep):
            raise SystemExit("native manifest contains an external path dependency: " + path)
'

printf '\nAll Corrosionex QA checks passed.\n'
