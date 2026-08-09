# EPIC001 Plan: Native Foundation, Provenance, and Reproducible Quality Gate

## Progress

- [ ] Phase 1.1: Define public node, config, value, result, commit, error, diagnostics, consistency, and deferred boundaries.
- [ ] Phase 1.2: Bootstrap the pinned Rustler crate with success, translated-error, and panic-containment smoke tests.
- [ ] Phase 1.3: Pin Corrosion provenance, licenses, supported targets, source strategy, and embedding-only change policy.
- [ ] Phase 1.4: Establish owner-thread, Tokio, scheduling, bounds, cancellation, panic, process-safety, and shutdown rules.
- [ ] Phase 1.5: Create executable `bin/qa_check.sh` with deterministic Elixir, Rust, source-audit, and clean-path stages.
- [ ] Phase 1.6: Add isolated path/endpoint/resource/child-BEAM test foundations and the required ADRs.
- [ ] Phase 1.7: Pass the epic gate, verify every Epic 1 criterion, and prepare the focused commit.

## Implementation Steps

1. Replace generated hello-world concepts with documented public module boundaries and explicit eventual-consistency, one-process, no-client-API, and no-direct-write constraints.
2. Create the native Rust crate and pinned toolchain, load it with Rustler, and expose only deterministic smoke functions that prove stable term and error translation plus panic containment.
3. Record the evaluated and selected exact Corrosion revision, import/fork mechanics, license inventory, CR-SQLite artifacts, target matrix, local-diff ledger, and restrictions on protocol changes.
4. Write the embedded runtime contract covering the dedicated owner thread, Tokio ownership, bounded commands, dirty scheduling, timeouts, owner death, destructor fallback, process-control prohibitions, and unrecoverable shutdown.
5. Add one fail-fast non-interactive QA script for Mix and Cargo format, warnings-as-errors compilation/check, Clippy, tests, source safety, provenance, and absolute-path audits.
6. Add temporary database, dynamic endpoint, native resource-counter, disposable child-BEAM, and clean-copy helpers; record ADRs for the core decisions.
7. Run and fix `bin/qa_check.sh`, confirm every acceptance criterion and scope boundary, review the final diff, and only then prepare the epic commit.

## Test Isolation Checklist

- [ ] Every filesystem fixture owns a unique temporary directory with deterministic cleanup.
- [ ] Endpoint helpers do not share hard-coded ports between concurrently running tests.
- [ ] Native smoke tests retain no runtime thread, socket, SQLite handle, or resource after completion.
- [ ] Panic-containment checks cannot terminate the main test BEAM.
- [ ] Clean-copy checks ignore build caches and require no sibling checkout or network service.
- [ ] Default tests use no credentials, external services, or execution-order assumptions.
- [ ] Resource checks use counters/barriers rather than arbitrary sleeps.

## Quality Gate

- [ ] Public and embedded-safety contracts are documented and internally consistent.
- [ ] Native success, translated-error, and panic-containment smoke tests pass.
- [ ] Provenance, licenses, target matrix, and local-change policy are complete.
- [ ] `bin/qa_check.sh` is executable, authoritative, and green from the root.
- [ ] Source/path audits find no process-control violation, secret, or absolute sibling dependency.
- [ ] No Corrosion agent, SQLite database, listener, or production SQL API exists yet.
- [ ] Commit title and informative body follow the commit rule.

## Commit Rule

After implementation, run only the repository gate from the repository root:

```sh
bin/qa_check.sh
```

Only if it passes and all Epic 1 criteria are complete, create one focused commit. Use `roadmap001 - epic 1 - establish native foundation and provenance`. The body must summarize the public/native boundaries, provenance decision, safety invariants, and tests executed by the QA gate. Do not commit failing, partial, optimistic, or out-of-scope work.
