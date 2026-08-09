# EPIC006 Spec: Operational Safety, Recovery, Capacity, and Coexistence

## Purpose

Harden Corrosionex for long-lived in-process operation by adding safe observability, watchdog/fatal policy, bounded overload behavior, backup/reseed operations, a measured resource envelope, and native SQLite coexistence verification.

## Reference Inputs

- Roadmap: `@meta/@pm/ROADMAP001.md`
- EPIC003 native owner, resource counters, shutdown policy, and supervision
- EPIC004 bounded SQL/cursor behavior
- EPIC005 membership, convergence, and independent-BEAM harness
- Corrosion backup, restore, reseeding, health, metrics, WAL maintenance, and fatal database behavior
- BEAM NIF lifecycle, symbol visibility, shared-library, and scheduler requirements

## Scope

In scope:

- bounded-cardinality `:telemetry` events and pull diagnostics
- runtime heartbeat, critical-task failure, database fatal-state, and unrecoverable-shutdown policy
- bounded queue/pool/write contention, interruption, cancellation, disk, WAL, and backpressure behavior
- safe checkpoint/backup and stopped-only restore/reseed primitives
- cluster/actor identity handling during backup/reseed
- one and several named embedded replicas with explicit path/address isolation
- measured cache/thread/FD/socket/memory envelope and conservative supported limits
- exported-symbol/linkage audit and coexistence with supported SQLite NIFs
- repeated lifecycle and resource soak coverage

Out of scope:

- pretending a deadlocked native thread can be killed safely from OTP
- automatic online destructive migration or transparent whole-cluster restore
- object-storage scheduling, retention, encryption, or authorization for backups
- an embedded Prometheus listener or global Rust tracing subscriber
- arbitrary-count or hostile multi-tenant claims
- automatic regionalization or state-domain partitioning

## Operational Contract

Telemetry is application-owned and reports operation/lifecycle identity, durations, result categories, queue/pool levels, version/member/gap/lag summaries, resource counts, cancellation, and fatal events. It never includes SQL parameter values, row contents, credentials, private keys, or unbounded actor/table labels.

A watchdog distinguishes an overloaded but progressing runtime from a stalled owner runtime or failed critical task. Recoverable failures become stable call/health errors. If bounded native shutdown cannot converge, Corrosionex marks the resource/path unrecoverable and optionally asks application policy to stop the BEAM; it never opens a replacement writer against the same files.

Backup coordinates with the live writer using Corrosion-safe SQLite operations. Restore/reseed is stopped-only, verifies input, handles actor and cluster identity explicitly, clears per-node state as required, and leaves scheduling/storage policy to the caller.

The certified resource envelope is measured, not inferred. Multiple replicas are supported only up to a tested conservative bound. The NIF hides native symbols where supported and proves it can coexist with another SQLite NIF as long as file ownership is disjoint.

## Acceptance Criteria

- Telemetry event names, measurements, metadata, cardinality, and redaction are documented and tested.
- Critical task exit, fatal SQLite state, runtime stall, and shutdown timeout are distinguishable.
- Queue saturation, pool exhaustion, write contention, timeout, cancellation, and disk failures remain bounded and observable.
- Backup produces a verified restorable database without exposing a partial publication.
- Restore/reseed refuses a running destination and preserves documented actor/cluster identity policy.
- One and the certified number of sibling replicas pass workload/lifecycle tests with published resource observations.
- Default embedded cache/resource settings are appropriate for the certified envelope rather than blindly inheriting a per-agent server default.
- Native symbol/linkage audits pass on every supported target.
- Corrosionex and another supported SQLite NIF load and operate against separate files in one BEAM.
- Repeated lifecycle soak returns tracked resources to baseline.

## Test Strategy

- Attach temporary telemetry handlers and assert exact events/redaction, then always detach them.
- Saturate bounded queues/pools with barriers and controlled callers; inject SQL interruption and storage errors deterministically where possible.
- Run unrecoverable stall/stop policy only in disposable child BEAMs.
- Back up, stop, restore/reseed, restart, and compare expected user state plus actor/cluster metadata.
- Measure native counters, OS threads, FDs, sockets, memory, WAL files, and temp artifacts at explicit quiescence points.
- Run one/two/more replica capacity steps and publish only the envelope that repeatedly passes.
- Inspect NIF exports/linkage with platform tools and load another SQLite NIF in clean consumer tests.

## Quality Bar

- Observability cannot alter correctness and remains safe by default.
- Every overload path has an explicit bound and stable failure category.
- Unrecoverable in-process state is never disguised as an ordinary restart.
- Recovery operations are explicit, verified, and stopped where required.
- Capacity and coexistence statements are backed by repeatable tests on supported targets.
- `bin/qa_check.sh` is green before the epic commit.
