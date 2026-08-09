#!/bin/sh
set -eu

mode=source
if [ "${1:-}" = "--precompiled" ]; then mode=precompiled; fi
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/corrosionex-consumer.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

mkdir -p "$tmp/package" "$tmp/consumer/lib" "$tmp/user-home"
rsync -a \
  --exclude=.git --exclude=_build --exclude=deps --exclude=target \
  --exclude=native/corrosionex_native/target --exclude=native/vendor/corrosion/target \
  --exclude=priv/native \
  "$root/" "$tmp/package/"

if [ "$mode" = precompiled ]; then
  test -s "$tmp/package/checksum-Elixir.Corrosionex.Native.exs"
fi

cat >"$tmp/consumer/mix.exs" <<'EOF'
defmodule CleanConsumer.MixProject do
  use Mix.Project
  def project do
    [
      app: :clean_consumer,
      version: "0.0.0",
      elixir: "~> 1.17",
      deps: [{:corrosionex, path: "../package"}, {:exqlite, "~> 0.35"}]
    ]
  end
  def application, do: [extra_applications: [:logger]]
end
EOF

cat >"$tmp/consumer/lib/smoke.ex" <<'EOF'
defmodule CleanConsumer.Smoke do
  def run do
    root = Path.join(System.tmp_dir!(), "corrosionex-clean-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    config = %Corrosionex.Config{path: Path.join(root, "node.db"), bind: "127.0.0.1:0", trusted_overlay: true}
    {:ok, node} = Corrosionex.Node.start_link(config)
    :ok = Corrosionex.apply_schema(node, "CREATE TABLE smoke (id TEXT NOT NULL PRIMARY KEY, value TEXT);")
    {:ok, _} = Corrosionex.execute(node, "INSERT INTO smoke VALUES (?, ?)", ["id", "ok"])
    {:ok, %{rows: [["ok"]]}} = Corrosionex.query(node, "SELECT value FROM smoke")
    :ok = Corrosionex.Node.close(node)

    {:ok, sqlite} = Exqlite.Sqlite3.open(":memory:")
    :ok = Exqlite.Sqlite3.execute(sqlite, "CREATE TABLE isolated (value TEXT)")
    :ok = Exqlite.Sqlite3.close(sqlite)

    File.rm_rf!(root)
    :ok
  end
end
EOF

mix_dir=$(dirname "$(command -v mix)")
elixir_dir=$(dirname "$(command -v elixir)")
erl_dir=$(dirname "$(command -v erl)")
export HOME="$tmp/user-home"
export MIX_HOME="$tmp/user-home/.mix"
export HEX_HOME="$tmp/user-home/.hex"
export MIX_ENV=prod

cd "$tmp/consumer"
if [ "$mode" = source ]; then
  export CORROSIONEX_BUILD=1
  mix local.hex --force >/dev/null
  mix deps.get
  mix run -e 'CleanConsumer.Smoke.run()'
else
  unset CORROSIONEX_BUILD
  PATH="$mix_dir:$elixir_dir:$erl_dir:/usr/local/bin:/usr/bin:/bin"
  export PATH
  if command -v cargo >/dev/null 2>&1; then
    echo "cargo unexpectedly visible in no-Rust consumer" >&2
    exit 1
  fi
  mix local.hex --force >/dev/null
  mix deps.get
  mix run -e 'CleanConsumer.Smoke.run()'
fi
mix release >/dev/null

echo "clean $mode consumer and Mix release passed"
