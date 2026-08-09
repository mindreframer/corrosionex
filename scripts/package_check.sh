#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/corrosionex-package.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

cd "$root"
export MIX_ENV=dev
CORROSIONEX_BUILD=1 mix docs --warnings-as-errors
mix hex.build --unpack --output "$tmp/package" >/dev/null

test -f "$tmp/package/mix.exs"
test -f "$tmp/package/LICENSE"
test -f "$tmp/package/NOTICE"
test -f "$tmp/package/native/vendor/corrosion/UPSTREAM.toml"
test -f "$tmp/package/native/vendor/corrosion/crates/corro-types/crsqlite-darwin-aarch64.dylib"
test -f "$tmp/package/native/corrosionex_native/build.rs"

if find "$tmp/package" -type d \( -name target -o -name _build -o -name deps \) | grep .; then
  echo "build cache included in package" >&2
  exit 1
fi
if find "$tmp/package" -type f -name corrosion -perm -111 | grep .; then
  echo "Corrosion executable included in package" >&2
  exit 1
fi
if grep -RIlE '(/[U]sers/[^ ]+|/[h]ome/[^ ]+|AKI[A][0-9A-Z]{16}|[B]EGIN (RSA |EC |OPENSSH )?PRIVATE KEY)' "$tmp/package" | grep .; then
  echo "absolute path or credential found in package" >&2
  exit 1
fi

printf 'package content and documentation checks passed (%s files)\n' "$(find "$tmp/package" -type f | wc -l | tr -d ' ')"
