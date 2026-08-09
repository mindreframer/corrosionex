# EPIC006 Plan: Operational Safety, Recovery, Capacity, and Coexistence

## Progress

- [x] Phase 6.1: Add documented redacted telemetry and bounded diagnostics for lifecycle, SQL, sync, queues, pools, resources, and failures.
- [x] Phase 6.2: Implement native heartbeat, critical-task/fatal detection, unrecoverable shutdown state, restart rejection, and stop-BEAM policy hook.
- [x] Phase 6.3: Harden bounded command/gossip queues, write contention, read-pool exhaustion, interruption, cancellation, WAL, disk, and backpressure behavior.
- [x] Phase 6.4: Add verified checkpoint/backup and stopped-only restore/reseed with explicit actor/cluster identity policy.
- [x] Phase 6.5: Measure repeated and multi-instance cache/thread/FD/socket/memory behavior and publish a conservative supported envelope.
- [x] Phase 6.6: Verify hidden symbols, linked libraries, target CR-SQLite loading, other-SQLite-NIF coexistence, and lifecycle soak convergence.
- [x] Phase 6.7: Pass the epic gate, verify every operational claim against evidence, and prepare the focused commit.

## Implementation Steps

1. Map native lifecycle/store/agent measurements into bounded-cardinality telemetry and pull diagnostics; document units, event pairing, metadata, and redaction.
2. Add progress heartbeat and task/fatal monitors, distinguish overload from stall, retain unsafe path/address reservations, and expose an application policy hook for controlled BEAM termination.
3. Exercise and tune queue, pool, write semaphore, SQL timeout/interrupt, cancellation, WAL threshold, disk/read-only, and gossip backpressure limits with stable errors.
4. Adapt Corrosion-safe backup/restore logic to in-process calls, atomically publish verified backups, require stopped restore/reseed, and test cluster/actor identity choices.
5. Run stepped one/multiple-replica workloads, tune embedded defaults such as page cache, record native/OS resource measurements, and state only the repeatedly verified envelope.
6. Hide/audit exports and linkage, verify every target's bundled CR-SQLite behavior, load another SQLite NIF against disjoint files, and run repeated start/work/stop soak tests.
7. Run and fix `bin/qa_check.sh`, review telemetry and native audit outputs, compare all documentation claims to test evidence, and only then prepare the epic commit.

## Test Isolation Checklist

- [x] Telemetry handlers are uniquely identified and detached in cleanup paths.
- [x] Captured telemetry/log/error data is scanned for SQL values, rows, credentials, and keys.
- [x] Saturation tests use explicit barriers and finite callers/queues.
- [x] Unrecoverable tests run only in disposable, forcibly reapable child BEAMs.
- [x] Backup/restore tests own separate source, staging, destination, and manifest paths.
- [x] Capacity steps use fresh paths/ports and explicit warm-up/quiescence boundaries.
- [x] Coexistence tests use disjoint database files and inspect actual native exports/linkage.

## Quality Gate

- [x] Telemetry/diagnostics contracts and redaction tests pass.
- [x] Watchdog, task failure, fatal DB, stall, shutdown-timeout, and unsafe-restart tests pass.
- [x] Queue/pool/write/disk/WAL/cancellation overload tests are bounded and green.
- [x] Backup, restore, reseed, and identity-policy drills pass.
- [x] Capacity envelope and embedded defaults are documented from repeatable measurements.
- [x] Symbol, linkage, target CR-SQLite, coexistence, and lifecycle soak checks pass.
- [x] `bin/qa_check.sh` is green and the diff contains no release-only or deferred feature scope.
- [x] Commit title and informative body follow the commit rule.

## Commit Rule

Run:

```sh
bin/qa_check.sh
```

Only if it passes and all Epic 6 criteria are complete, create one focused commit using `roadmap001 - epic 6 - harden embedded operations and recovery`. The body must summarize observability, fatal policy, overload bounds, recovery, capacity, coexistence, and exact QA/audit evidence. Do not publish unsupported capacity or recoverability claims.
