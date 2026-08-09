# AGENTS.md

## Roadmaps

- Work is roadmap-driven. Treat a roadmap as an execution contract.
- Layout: one `@meta/@pm/ROADMAP00X.md`; each roadmap has seven epics and each epic has seven phases.
- Each epic has a spec and a plan in `@meta/@pm/roadmap00x/`. The plan contains the phase checkboxes.
- Read the roadmap overview and every epic file completely before coding.
- Execute epics and phases in dependency order.
- Implement the matching unit, integration, lifecycle, and conformance tests for every phase and epic.
- Check a phase only when its implementation, tests, documentation, and acceptance criteria pass. Never check work optimistically.
- After every epic, run `bin/qa_check.sh`. Fix all failures.
- Commit each green epic as `roadmap00x - epic x - <outcome>` with a concise body stating the result and verification.
- Given a roadmap, finish it end to end. Do not stop between phases or ask routine questions; inspect, make the smallest reasonable assumption, and continue.

## Native Boundary

- Corrosionex embeds Corrosion inside the BEAM through a Rustler NIF. It must not launch a Corrosion executable, Port, HTTP API, PostgreSQL listener, admin socket, or other client-facing service.
- Preserve Corrosion's CR-SQLite, gossip, SWIM, QUIC, anti-entropy, conflict-resolution, and bookkeeping behavior. Change only the wiring required for safe embedding unless a roadmap explicitly authorizes more.
- Every writable SQL operation must pass through Corrosion's timestamp, transaction, bookkeeping, commit, and broadcast path. Never expose a raw writable SQLite connection.
- Native work must not block normal BEAM schedulers. Long-lived Corrosion work belongs to a dedicated native owner thread and Tokio runtime; bounded calls use dirty scheduling or message-based completion.
- Native resources require explicit ownership, cancellation, idempotent close, bounded shutdown, task-failure reporting, and destructor fallback.
- Never install process signal handlers, call `exit`, abort the VM, fork, daemonize, or install a process-global allocator from the embedded path.
- Treat a native shutdown timeout or runtime stall honestly. Do not pretend that restarting an Elixir process can safely recover an unjoinable native thread.

## Code

- Use the least abstraction that solves the current roadmap phase.
- Prefer direct, readable, maintainable code. Avoid speculative frameworks and backend abstractions without a second implementation.
- Minimize dependencies. Each dependency adds build, security, upgrade, and release cost.
- Keep the Elixir API independent of any consuming application.
- Keep vendored Corrosion provenance, local embedding changes, licenses, and the pinned revision auditable.
- Keep roadmap commits focused. Do not mix unrelated cleanup into an epic.

## Tests

- Default tests must be isolated, deterministic, bounded, and independent of execution order.
- Use unique database paths and dynamically allocated endpoints. Never reuse a writable database path between concurrent tests.
- Prefer explicit readiness signals, barriers, counters, and bounded polling to arbitrary sleeps.
- Multi-node conformance uses independent BEAM OS processes and Corrosion's real QUIC transport; Erlang distribution may control fixtures but must not carry replicated database changes.
- Resource tests account for native owners, Tokio tasks, OS threads, sockets, file descriptors, SQLite handles, temporary CR-SQLite artifacts, and database files.
- Tests that intentionally terminate a BEAM or exercise unrecoverable native failure run in disposable child BEAMs.

## Release

- A finished roadmap normally bumps the version. Synchronize Mix, Cargo, lockfiles, changelog, README, docs, metadata, examples, vendored revision notes, and compatibility statements.
- Run full QA, documentation, package, license, security, clean-consumer, and multi-BEAM conformance checks before release.
- Run the precompiled-NIF pipeline only after source-build QA is green.
- Monitor every target until completion. Never dispatch release work and walk away.
- If a failure makes a run doomed, cancel remaining jobs, fix it, rerun the complete relevant gate, and monitor again.
- Verify the exact native artifact matrix, smoke tests, checksums, release tag, package contents, and no-Rust consumer tests.
- Generate checksums only from published binaries. Report success only after source tests, artifacts, checksums, consumers, package documentation, and CI are all verified.
