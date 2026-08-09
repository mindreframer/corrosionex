# Typed SQL and schemas

Corrosionex accepts SQLite `nil`, signed 64-bit integers, finite floats, UTF-8 strings, and explicit `%Corrosionex.Value.Blob{}` values. Binary Elixir strings are text only when valid UTF-8; use `Corrosionex.Value.blob/1` for arbitrary bytes. Parameters may be positional lists or named maps.

```elixir
:ok = Corrosionex.apply_schema(node, """
CREATE TABLE services (
  id TEXT NOT NULL PRIMARY KEY,
  address TEXT,
  revision INTEGER NOT NULL DEFAULT 0
);
""")

{:ok, commit} =
  Corrosionex.execute(node,
    "INSERT INTO services (id, address) VALUES (?, ?)",
    ["api-1", "10.0.0.3"])

{:ok, result} =
  Corrosionex.query(node,
    "SELECT id, address FROM services WHERE id = :id",
    %{id: "api-1"})
```

`commit.version` is an origin-local CR-SQLite database version, or `nil` for a no-op. It is not a remote acknowledgement. A bounded ordered statement list creates at most one origin version:

```elixir
{:ok, commit} = Corrosionex.transaction(node, [
  {"UPDATE services SET address = ? WHERE id = ?", ["10.0.0.4", "api-1"]},
  {"UPDATE services SET revision = revision + 1 WHERE id = ?", ["api-1"]}
])
```

Any statement error rolls back the whole list and broadcasts nothing. Elixir callback transactions and raw writable connections are intentionally absent.

## Streaming

Eager queries enforce row and byte limits. Larger reads use a pull stream; each fetch reruns a bounded read-only subquery with a finite limit and offset, so no whole result is materialized across the NIF boundary.

```elixir
{:ok, rows} = Corrosionex.stream(node,
  "SELECT id, address FROM services ORDER BY id",
  [], batch_rows: 128)

Enum.take(rows, 10)
```

Early halt closes the cursor. Caller death is monitored natively, and node close drops every cursor/read ownership. Streams are local stale-read snapshots only at each bounded fetch; ROADMAP001 does not promise a cross-batch SQLite snapshot.

## Schema restrictions

Schema SQL uses Corrosion's parser and `crsql_as_crr` conversion. Replicated tables need non-null primary keys. Foreign keys and unique indexes other than primary keys are unsupported. Non-null non-primary columns require defaults. Reloads may add tables, columns, and non-unique indexes; drops, changed columns, and primary-key changes fail and require a stopped reseed workflow. `schema_paths` are applied at startup and `reload_schema/1` explicitly rereads them.

All SQL, parameter, statement, row, byte, batch, queue, and timeout limits are validated. Errors never include bound parameter values or returned rows.
