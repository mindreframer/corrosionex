# EPIC001 Spec: Native Foundation, Provenance, and Reproducible Quality Gate

## Purpose

Establish Corrosionex's standalone Elixir/Rust package boundary, pinned Corrosion provenance, embedded native-safety contract, isolated test foundations, and one reproducible quality gate before starting a database or network runtime.

## Reference Inputs

- Roadmap: `@meta/@pm/ROADMAP001.md`
- Existing generated Mix scaffold
- Corrosion source and documentation at pinned upstream revision `04e9bf2cb7de8516d0ae7631c3e7809601b0b7f5` as the initial revision to evaluate and either retain or replace explicitly during Phase 1.3
- Rustler resource, dirty-scheduler, panic-containment, and precompiled-NIF conventions
- Apache-2.0 and bundled third-party license requirements

## Scope

In scope:

- initial `Corrosionex`, node, config, SQLite value, query result, commit descriptor, error, and diagnostics module boundaries
- explicit eventual-consistency, one-process, no-client-server, and no-direct-write contracts
- a native Rust crate with pinned toolchain-compatible dependencies and minimal loadable Rustler NIF
- deterministic native success and translated-error smoke calls
- exact Corrosion provenance, vendoring/fork policy, local-change ledger, license inventory, and supported-target inventory
- owner-thread, Tokio, command-bound, dirty-scheduling, panic, cancellation, destruction, signal, process-control, and unrecoverable-shutdown rules
- executable `bin/qa_check.sh` for deterministic Elixir/Rust checks and source audits
- isolated temporary database, dynamic endpoint, native-counter, and child-BEAM test foundations
- concise ADRs for embedding, writable SQL ownership, provenance, and deferred APIs

Out of scope:

- importing or compiling the production Corrosion agent
- opening SQLite or loading CR-SQLite
- binding QUIC, HTTP, PostgreSQL, admin, or telemetry listeners
- production query, write, transaction, schema, membership, or synchronization behavior
- Port/executable, Ecto, subscription, recovery, or packaging implementations

## Foundation Contract

The public package presents Elixir-owned validation and stable tagged results over a narrow Rustler seam. The NIF is a shared library loaded into the BEAM; it is not a service executable. No normal BEAM scheduler may perform long-running native work, and no panic may unwind across a callable NIF boundary.

Corrosion remains the source of synchronization correctness. The package records one exact source revision, preserves all licenses, and keeps every local change reviewable and limited to lifecycle, API extraction, configuration, observability, or process-safety wiring. Gossip, CRDT conflict resolution, version bookkeeping, synchronization, and transport algorithms are not rewritten.

`bin/qa_check.sh` is authoritative. Later epics extend it rather than adding competing release gates. No committed build may depend on an absolute path or sibling checkout.

## Acceptance Criteria

- Initial public modules and deferred boundaries are documented.
- The native crate and Rust toolchain are pinned and load through Rustler.
- One deterministic success call and one translated native error pass through the public Elixir API.
- Panic containment, dirty scheduling, native ownership, cancellation, and shutdown rules are explicit.
- Corrosion revision, license, local-change policy, and target support are recorded.
- Test helpers allocate isolated paths/endpoints and can observe native-resource baselines.
- `bin/qa_check.sh` is executable and passes from the project root.
- Source audits reject committed absolute sibling paths and process-control use in the future embedded path.
- No database, agent, listener, or production SQL behavior is introduced.

## Test Strategy

- Exercise NIF loading, a stable success term, a normal translated Rust error, and a contained test panic in a disposable child BEAM if required.
- Build from a copied clean source tree to detect absolute path and undeclared sibling dependencies.
- Allocate unique temporary directories and dynamically reserved endpoints without sharing mutable fixtures.
- Provide deterministic native resource counters rather than timing-based leak assertions.
- Verify source/provenance manifests and license files mechanically.
- Run all Elixir and Rust checks through `bin/qa_check.sh` without network services or credentials.

## Quality Bar

- The generated hello-world API no longer defines project direction.
- Public documentation does not overstate consistency, durability, transaction, or platform guarantees.
- Native smoke code performs no long-lived work and leaks no resource.
- No panic crosses the NIF boundary, no normal scheduler is blocked, and no process-global behavior is installed.
- Provenance is reproducible and auditable before upstream code enters the package.
- `bin/qa_check.sh` is green before the epic commit.
