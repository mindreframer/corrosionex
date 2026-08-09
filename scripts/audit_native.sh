#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
artifact=$(find "$root/priv/native" -maxdepth 1 -type f \( -name 'libcorrosionex_native.so' -o -name 'libcorrosionex_native.dylib' \) | head -1)
[ -n "$artifact" ] || { echo "native artifact not found" >&2; exit 1; }

case "$(uname -s)" in
  Darwin)
    exports=$(nm -gU "$artifact" | awk '{print $NF}' | grep -Ev '^(_nif_init|_GFp_armcap_P)$' || true)
    [ -z "$exports" ] || { echo "unexpected exported native symbols:" >&2; echo "$exports" >&2; exit 1; }
    otool -L "$artifact" >/dev/null
    ;;
  Linux)
    exports=$(nm -D --defined-only "$artifact" | awk '{print $NF}' | grep -Ev '^(_?nif_init|rust_eh_personality)$' || true)
    [ -z "$exports" ] || { echo "unexpected exported native symbols:" >&2; echo "$exports" >&2; exit 1; }
    ldd "$artifact" >/dev/null
    ;;
  *)
    echo "unsupported native audit host" >&2
    exit 1
    ;;
esac

if find "$root/priv" -type f -perm -111 | grep -v 'libcorrosionex_native' >/dev/null; then
  echo "unexpected executable in priv" >&2
  exit 1
fi

echo "native export and linkage audit passed: $artifact"
