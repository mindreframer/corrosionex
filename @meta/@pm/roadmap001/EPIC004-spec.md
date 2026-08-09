# EPIC004 Spec: Typed SQL, Transactions, Streaming Reads, and Schema

## Purpose

Provide a safe SQLite-like Elixir data API with typed values, bounded reads, atomic statement-list transactions, and additive schema management while guaranteeing that every mutation uses Corrosion's complete local-change pipeline.

## Reference Inputs

- Roadmap: `@meta/@pm/ROADMAP001.md`
- EPIC002 protocol-neutral store service and broadcastable transaction path
- EPIC003 native resource, bounded command seam, lifecycle, and OTP owner
- Corrosion `Statement`, `SqliteValue`, schema parser/constraints, read pool, write-priority pool, and SQL interruption behavior

## Scope

In scope:

- null, signed 64-bit integer, IEEE real, UTF-8 text, and explicit arbitrary blob values
- positional and named parameters with validated counts/sizes
- column metadata, typed rows, affected-row counts, elapsed time, actor ID, and local database version
- read-only query preparation and bounded eager query results
- pull-based batched query streams/cursors with cancellation and owner cleanup
- one-statement writes through the broadcastable store path
- ordered statement-list transactions with one commit/rollback boundary
- file-based and explicit additive schema application/reload
- query/write/transaction/schema error translation, interruption, and bounds

Out of scope:

- raw SQLite connection exposure or direct Exqlite/Ecto access
- arbitrary SQL scripts or multiple unparsed statements in one statement string
- Elixir callback transactions
- Ecto schemas, changesets, migrations, or adapters
- live query/table subscriptions
- remote commit acknowledgement, causal reads, or linearizability
- destructive schema migration or automatic reseed

## SQL and Transaction Contract

`query` accepts exactly one read-only SQLite statement. Eager results are permitted only within configured row/byte limits; larger work uses a pull-based stream. Stream opening owns a native cursor/read connection, each demand returns at most one bounded batch, and early halt, caller exit, timeout, node close, or SQL failure releases it.

`execute` accepts exactly one mutating statement and invokes EPIC002's broadcastable write service. Success returns affected rows and a commit descriptor containing local actor ID and optional database version. A statement that changes no CRR state may return no version. The descriptor proves only local commit; it is not a quorum acknowledgement.

`transaction` accepts a bounded ordered list of `(SQL, parameters)` statements and executes all statements inside one immediate Corrosion transaction. Any validation/SQL/timeout failure rolls back the complete list and emits no local version or broadcast. Success emits no more than one local database version representing the origin transaction.

Schema APIs use Corrosion's parser and additive migration behavior. Unsupported foreign keys, unique indexes beyond primary keys, nullable/default violations, primary-key changes, drops, and column mutation return stable errors.

## Acceptance Criteria

- Every documented SQLite value round-trips without text/blob ambiguity.
- Invalid parameter shape, count, size, SQL size, statement count, and timeout fail before unbounded work.
- Queries reject mutating statements.
- Eager query limits are enforced and streaming reads remain bounded by batch/result configuration.
- Early stream halt and caller death release cursor and read-pool resources.
- Local write success is immediately visible locally and produces the expected commit descriptor.
- No-op mutations do not invent a replicated version.
- Statement-list failure rolls back every statement and broadcasts nothing.
- Successful multi-statement mutation creates at most one origin version.
- Schema constraints and additive reload behavior match Corrosion.
- No API returns a raw writable connection.

## Test Strategy

- Round-trip edge values: integer limits, finite real values, null, empty/Unicode/NUL-containing text, empty blob, and arbitrary bytes.
- Generate deterministic result sets larger than eager and stream batch limits.
- Halt streams at exact batch boundaries and kill cursor owners, then inspect pool/resource counters.
- Inspect bookkeeper/broadcast state after writes, no-ops, successful transactions, SQL errors, timeouts, and explicit rollback cases.
- Apply valid additive schemas and each unsupported schema category to isolated databases.
- Exercise query interruption and close while callers are active with explicit barriers.

## Quality Bar

- No unbounded query result or statement list is materialized across the NIF boundary.
- No mutation path bypasses Corrosion's timestamp/bookkeeper/commit/broadcast sequence.
- Text and blob types are explicit and stable.
- Timeouts interrupt SQLite work where supported and always release ownership.
- Errors identify operation/category without leaking parameter values by default.
- `bin/qa_check.sh` is green before the epic commit.
