# EPIC002 Spec: Client-API-Free Embedded Corrosion Core

## Purpose

Adapt the pinned Corrosion source into a programmatically owned Rust runtime that retains SQLite/CR-SQLite and the complete peer synchronization engine while omitting executable lifecycle and every client-facing server.

## Reference Inputs

- Roadmap: `@meta/@pm/ROADMAP001.md`
- EPIC001 provenance, native-safety contract, ADRs, test foundations, and QA gate
- Pinned Corrosion `corro-agent`, `corro-types`, schema, store, spawn, and tripwire code
- Corrosion's existing `make_broadcastable_changes`, `insert_local_changes`, `broadcast_changes`, and `start_with_config` behavior

## Scope

In scope:

- a self-contained pinned Corrosion source subtree with preserved licenses and local-diff ledger
- reusable read and broadcastable write/store behavior extracted from HTTP-specific modules
- embedded configuration with no required HTTP address or client listener
- startup of SQLite/CR-SQLite, schema, pools, SWIM, QUIC peer endpoint, broadcast, apply, sync, and maintenance tasks
- programmatic non-signal startup, readiness, cancellation, fatal-state observation, and shutdown
- per-agent critical-task ownership and failure reporting
- isolation/disablement of executable-owned globals and listeners on embedded paths
- Rust tests for store semantics, schema, sockets, task failure, and shutdown

Out of scope:

- Rustler terms, NIF resources, OTP supervision, or Elixir runtime calls
- changing CR-SQLite merge semantics, wire formats, Foca/SWIM, Quinn/QUIC, sync algorithms, or bookkeeping rules
- HTTP, PostgreSQL, admin, Prometheus, Consul, template, CLI, backup, or restore servers
- public SQL streaming and Elixir parameter/result marshalling

## Embedded Core Contract

The embedded core starts one Corrosion replica with a database path and peer networking configuration. Its only listener is the configured QUIC peer endpoint. It does not require or bind an HTTP address and does not start PostgreSQL, admin, metrics, Consul, or template services.

The store service preserves the exact local mutation sequence: acquire Corrosion's prioritized write path and bookkeeper lock, set the logical timestamp, execute the transaction, discover/book local CR-SQLite changes, commit, update bookkeeper state, and schedule the complete version for broadcast. Read helpers use Corrosion-owned read connections and enforce read-only prepared statements.

The embedded handle owns all critical tasks for one agent. Programmatic shutdown rejects new work, trips a non-signal cancellation source, drains owned services within a bound, closes pools/endpoints, and reports completion or an explicit unrecoverable timeout. Critical task failure becomes handle state; it is never silently hidden behind a detached Tokio task.

## Acceptance Criteria

- The selected Corrosion source and every local embedding modification are present, licensed, and auditable.
- A Rust integration test starts an agent without a client API address.
- Socket inspection observes the expected UDP/QUIC peer endpoint and no Corrosion TCP client listener.
- Read-only queries work through the extracted store service.
- Mutations produce the expected local CR-SQLite version, bookkeeper update, and broadcast input.
- No-op transactions produce no broadcast version.
- Additive schema application retains upstream constraints.
- Startup and shutdown use programmatic cancellation, not OS signals or process exit.
- Critical task failure and fatal database state are observable.
- No synchronization or conflict-resolution algorithm is reimplemented.

## Test Strategy

- Use isolated temporary databases and loopback UDP endpoints for Rust tests.
- Assert listener facts through bound endpoint state or OS socket inspection rather than log text.
- Inspect broadcast channels/bookkeeper state after local writes and no-op writes.
- Inject controlled task completion/failure through test seams and assert fatal propagation.
- Exercise repeated start/stop, partial startup failure, and timeout paths with explicit barriers.
- Compare the local patch ledger mechanically to the pinned imported revision.
- Run the inherited focused Corrosion tests needed to protect store, sync, and schema behavior.

## Quality Bar

- Client API removal does not weaken or duplicate the replication engine.
- No executable signal, exit, allocator, tracing-subscriber, or metrics-listener assumption enters embedded startup.
- Every critical task is owned or intentionally documented as runtime-scoped and cancelled on runtime drop.
- Writes cannot bypass timestamping, bookkeeping, commit, and broadcast.
- The embedded core is usable from Rust without Rustler.
- `bin/qa_check.sh` is green before the epic commit.
