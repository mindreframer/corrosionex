# EPIC002 Plan: Client-API-Free Embedded Corrosion Core

## Progress

- [x] Phase 2.1: Establish the pinned self-contained Corrosion source subtree, licenses, drift check, and local-diff ledger.
- [x] Phase 2.2: Extract reusable read and broadcastable transaction behavior from HTTP-specific modules.
- [x] Phase 2.3: Make HTTP, PostgreSQL, admin, telemetry-listener, Consul, and template client APIs absent in embedded config/startup.
- [x] Phase 2.4: Add programmatic embedded start, readiness, fatal observation, cancellation, task ownership, and shutdown.
- [x] Phase 2.5: Isolate or disable executable-owned global tasks, signals, allocators, tracing installation, metrics listeners, and wait logic.
- [x] Phase 2.6: Verify local SQL, broadcast generation, schema, sockets, task failure, partial startup, and clean shutdown in Rust tests.
- [x] Phase 2.7: Pass the epic gate, audit every embedding change, and prepare the focused commit.

## Implementation Steps

1. Import only the required pinned Corrosion workspace content, preserve attribution and licenses, document build inputs/CR-SQLite binaries, and add a mechanical upstream/local-diff report.
2. Move query and mutation orchestration into a protocol-neutral store module used by existing adapters where retained, preserving upstream transaction sequencing exactly.
3. Introduce an embedded configuration/start mode that does not require, bind, or launch any client-facing API while leaving QUIC peer configuration intact.
4. Create an embedded Rust handle that owns setup readiness, non-signal tripwire, critical task set, fatal-state channel, cancellation, and bounded shutdown.
5. Audit process-global/static behavior and ensure embedded paths install no signals, process exit, allocator, global subscriber, Prometheus listener, or all-agents global shutdown wait.
6. Add isolated Rust tests for read-only enforcement, writes/no-ops, versions/bookkeeping/broadcast, schema constraints, socket facts, task failure, failed startup, and repeated shutdown.
7. Run and fix `bin/qa_check.sh`, verify protocol code remained inherited, inspect the local patch ledger, and only then prepare the epic commit.

## Test Isolation Checklist

- [x] Every agent test uses a unique database path and dynamic UDP endpoint.
- [x] No test binds a client-facing TCP endpoint or relies on Corrosion logs for readiness.
- [x] Broadcast assertions use owned test receivers and do not depend on timing sleeps.
- [x] Task-failure tests use explicit injected completion/failure points.
- [x] Shutdown tests account for tasks, pools, endpoints, files, and CR-SQLite temporary artifacts.
- [x] Inherited Corrosion tests do not share global path/port state.
- [x] No test depends on a sibling Corrosion checkout after import.

## Quality Gate

- [x] Provenance drift and local-diff reports are complete and expected.
- [x] Store extraction preserves timestamp/bookkeeper/commit/broadcast ordering.
- [x] Embedded startup exposes only peer QUIC networking.
- [x] Programmatic readiness, fatal state, cancellation, and shutdown tests pass.
- [x] Process-global safety scans pass for embedded paths.
- [x] `bin/qa_check.sh` is green and the diff contains no Elixir SQL API or protocol rewrite.
- [x] Commit title and informative body follow the commit rule.

## Commit Rule

Run:

```sh
bin/qa_check.sh
```

Only if it passes and all Epic 2 criteria are complete, create one focused commit using `roadmap001 - epic 2 - embed the client-api-free Corrosion core`. The body must summarize source provenance, store extraction, omitted executable services, lifecycle/task ownership, and verification performed. Do not commit failing, partial, or unaudited vendored changes.
