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

stage "Source and path audit"
scripts/audit_source.sh

stage "Standalone manifest"
metadata=$(cargo +1.89.0 metadata --locked --no-deps --format-version 1 --manifest-path native/corrosionex_native/Cargo.toml)
printf '%s' "$metadata" | grep -q 'corrosionex_native'
if printf '%s' "$metadata" | grep -qE '(/Users/.*/corrosion[/"]|/home/.*/corrosion[/"]|\.\./corrosion)'; then
  echo "native manifest contains a sibling Corrosion dependency" >&2
  exit 1
fi

printf '\nAll Corrosionex QA checks passed.\n'
