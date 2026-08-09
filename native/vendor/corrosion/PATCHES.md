# Corrosionex embedding patch ledger

Upstream revision: `04e9bf2cb7de8516d0ae7631c3e7809601b0b7f5`.

Allowed modified upstream files:

- `Cargo.toml` / `Cargo.lock` — limit the imported workspace to package-owned crates and lock the resulting graph.
- `crates/corro-types/src/config.rs` — permit an embedded configuration with no client API address.
- `crates/corro-agent/src/lib.rs` — export the store and lifecycle seams.
- `crates/corro-agent/src/agent/mod.rs` — export embedded setup/start functions.
- `crates/corro-agent/src/agent/setup.rs` — skip all TCP client listener binding in embedded mode.
- `crates/corro-agent/src/agent/run_root.rs` — skip HTTP and PostgreSQL startup while retaining CR-SQLite, SWIM, QUIC, broadcast, apply, synchronization, and maintenance.
- `crates/corro-agent/src/api/public/mod.rs` — consume the protocol-neutral store service instead of owning mutation orchestration.

Allowed added files:

- `crates/corro-agent/src/store.rs` — extracted timestamp/bookkeeper/change extraction/commit/broadcast write path and read-only store query.
- `crates/corro-agent/src/embedded.rs` — programmatic readiness, fatal observation, cancellation, task ownership, and bounded shutdown.
- `crates/corro-agent/tests/embedded.rs` — no-client-listener, write/no-op/bookkeeping/query, failed-start, and shutdown tests.
- `UPSTREAM.toml`, `UPSTREAM.sha256`, `PATCHES.md`, `THIRD_PARTY.md` — provenance and license audit material.

No CR-SQLite conflict behavior, version bookkeeping, change representation, Foca/SWIM, Quinn/QUIC, broadcast, or anti-entropy algorithm is modified.
