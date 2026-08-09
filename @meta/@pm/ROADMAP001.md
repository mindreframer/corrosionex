# ROADMAP001 — Corrosionex: Embedded Eventually Consistent SQLite for Elixir

- **Status:** Complete
- **Scope:** Initial in-process implementation and `0.1.0` release
- **Primary interface:** Elixir
- **Native implementation:** Rust via Rustler
- **Replication engine:** pinned Corrosion source with an auditable embedding patch set

## 1. Goal

Build Corrosionex as a standalone Elixir package that embeds the real Corrosion synchronization engine inside the BEAM process. An Elixir application must be able to supervise a local SQLite replica, execute SQL against it, and eventually synchronize CRDT-managed state with dynamically available peers without installing, launching, or maintaining a Corrosion executable.

The initial use case is distributed administration, service-discovery, topology, capacity, and database-cluster metadata. Nodes generally own and republish their own rows, readers need a quickly available local global picture, and availability during partitions is more important than global serializability.

Corrosionex must inherit Corrosion's CR-SQLite conflict handling, version bookkeeping, SWIM membership, QUIC transport, broadcast dissemination, and anti-entropy synchronization. It must not reimplement these algorithms in Elixir. HTTP, PostgreSQL, CLI, admin-socket, Consul, and template layers are omitted; the embedded SQL facade replaces their client boundary.

The result is one operating-system process: the BEAM plus a loadable native library. A NIF remains a physical shared-library artifact, but there is no executable, child process, Port, daemon, or separately operated service.

## 2. In Scope

- A normal Mix package named `:corrosionex` with public `Corrosionex` modules.
- Rustler NIF loading from the application `priv` directory.
- A pinned, licensed, independently buildable Corrosion source snapshot or fork with documented embedding-only changes.
- A client-API-free Corrosion runtime: SQLite/CR-SQLite, SWIM, QUIC, gossip, synchronization, and schema handling only.
- One dedicated native owner thread and multi-thread Tokio runtime per running Corrosion replica.
- OTP supervision, owner-aware resources, explicit readiness, idempotent close, bounded shutdown, and fatal-state reporting.
- Typed SQLite parameters and results.
- Bounded queries and pull-based query streaming.
- Single-statement writes and atomic ordered statement-list transactions through Corrosion's broadcastable write path.
- Additive Corrosion schema files and explicit schema application/reload.
- Static-address and DNS bootstrap, advertised addresses, plaintext-on-trusted-overlay mode, and Corrosion TLS/mTLS configuration.
- Local status, actor identity, cluster identity, members, health, and synchronization diagnostics.
- Real multi-BEAM convergence, restart, fresh-join, conflict, partition-recovery, and lifecycle conformance tests.
- Telemetry and diagnostics suitable for application-owned monitoring.
- Source builds and a verified precompiled-NIF release matrix for supported targets.

## 3. Explicitly Deferred

- A Port or executable backend. The public API should not prevent one later, but ROADMAP001 implements only the native backend.
- HTTP, PostgreSQL wire protocol, admin socket, Prometheus listener, Consul ingestion, Rhai templates, or a bundled web framework.
- Ecto, `Ecto.Repo`, an Ecto adapter, and automatic Ecto migrations.
- Arbitrary SQL live-query subscriptions and table-update subscriptions.
- Elixir callback transactions that hold a native write transaction while arbitrary Elixir code executes.
- Global uniqueness beyond primary keys, foreign keys, distributed constraints, linearizable reads, consensus, quorum write acknowledgements, and exactly-once behavior.
- Automatic membership authorization, application placement, row ownership, lease, TTL, or business-policy enforcement.
- Automatic regionalization, sharding, database routing, or a global state-domain planner.
- Online destructive migrations, removal or mutation of CRR columns, and transparent recovery from every incompatible upstream upgrade.
- Windows, Intel macOS, musl, and other targets not backed by a verified CR-SQLite artifact in the pinned Corrosion source.

## 4. Architecture Principles

1. **Correctness by inheritance:** use Corrosion's synchronization engine and CR-SQLite behavior. Do not translate the protocol into Elixir.
2. **One process, honest native artifact:** ship a NIF inside the Mix release, never a service executable or child process.
3. **No hidden client server:** embedded mode binds only the QUIC peer endpoint required for replication. It starts no TCP client API, admin socket, or metrics listener.
4. **Writes are Corrosion writes:** every mutation acquires Corrosion's write serialization and bookkeeper, sets its logical timestamp, records the local version, commits, and schedules broadcast. Raw writable SQLite access is forbidden.
5. **Local reads:** reads use Corrosion-owned read-only pool connections against the live WAL database and never pass through HTTP.
6. **Dedicated native owner:** each replica's Tokio runtime and agent live on a dedicated OS thread, not a BEAM scheduler. Elixir processes own opaque resources and communicate through a bounded command seam.
7. **Explicit lifecycle:** start, readiness, cancellation, shutdown, native task failure, owner death, and unrecoverable stalls have observable state and bounded behavior.
8. **Bounded interfaces:** SQL, parameter count, statement count, result rows, result bytes, stream batch size, command queues, and timeouts have validated limits.
9. **Stable Elixir contract:** native errors become documented tagged Elixir errors. Panics, Rust implementation details, credentials, SQL values, and CR-SQLite internals are not leaked by default.
10. **Application-neutral package:** no module, schema, configuration, or test depends on a particular consuming database server.
11. **Owner-oriented data model:** documentation favors rows keyed by stable owner IDs and complete-state republication. The library explains conflict behavior but does not impose application schemas.
12. **Operational blast-radius awareness:** documentation and tests treat this as an available, eventually consistent metadata plane—not a financial ledger, lease service, or consensus database.

## 5. Required Consistency and SQL Invariants

- A successful local write is immediately visible to subsequent local reads after commit.
- A successful local write does not claim that another replica has received it.
- Writes committed on a node that disappears before dissemination may be lost to surviving replicas.
- Every reachable healthy replica eventually converges after receiving the same complete change set.
- Concurrent writes to the same CRDT-managed cell resolve according to the pinned CR-SQLite semantics; they do not provide business-aware merge logic.
- Origin transactions are applied as complete versioned changesets, but concurrent transactions may merge into a globally observed state that was not produced serially by either origin.
- Replicated tables require non-null primary keys. Unique indexes other than the primary key and foreign keys are unsupported.
- Non-null non-primary columns require defaults. Initial schema evolution is additive; destructive changes require an explicit reseed workflow.
- Reads may be stale relative to remote commits. ROADMAP001 does not promise causal or linearizable cross-node reads.
- Direct reads and writes from Exqlite, Ecto SQLite, or another SQLite engine are not part of the public contract. In particular, no external writable connection may touch a running Corrosionex database.

## 6. Required Native and Lifecycle Invariants

- Embedded startup does not install SIGINT/SIGTERM handlers, process-global log subscribers, a process-global allocator, or client-facing listeners.
- No embedded path calls `exit`, `_exit`, `abort`, `fork`, daemonization functions, or equivalent process-control behavior.
- Long-running setup, SQL, shutdown, and synchronization work never occupies a normal BEAM scheduler.
- Rust panics are caught at callable NIF boundaries; failures in spawned critical tasks are monitored and reported to the native owner rather than silently disappearing.
- Elixir owner death requests native cancellation even when `terminate/2` does not run.
- Explicit close is idempotent, rejects new commands, trips the agent, closes subscriptions/readers, waits for tracked tasks within a bound, closes SQLite pools and sockets, and joins the owner thread.
- A native runtime that cannot stop within its bound is reported as unrecoverable. The library must not start a second writer for the same database path or claim that ordinary OTP restart repaired the native thread.
- Multiple resources cannot own the same canonical database path or peer bind address in one BEAM.
- Tests prove repeated open/close and failed startup return native owner, task, thread, SQLite, socket, file-descriptor, and temporary-artifact counts to baseline.
- Loading Corrosionex beside other native SQLite libraries is tested for symbol isolation; database files remain strictly engine-owned and disjoint.

## 7. Quality Policy and Epic Gate

`bin/qa_check.sh` is the single project quality entry point. It must eventually cover:

- Elixir formatting, warnings-as-errors compilation, static analysis where configured, tests, documentation, and package checks.
- Rust formatting, pinned-toolchain build/check, Clippy with warnings denied, Rust tests, and embedded process-safety scans.
- Native resource, cancellation, owner-death, repeated lifecycle, and scheduler-responsiveness tests.
- Real independent-BEAM QUIC convergence and recovery conformance.
- Clean source-build and clean precompiled-binary consumer tests.
- License, vendored provenance, package-content, secret-redaction, and supported-target checks.

An epic is complete only when all seven phases, deliverables, and acceptance criteria are complete. At the end of every epic:

1. Run `bin/qa_check.sh` from the repository root.
2. Fix every failure; do not waive checks to close the epic.
3. Confirm the epic's acceptance criteria and deferred boundaries.
4. Review the diff for generated artifacts, credentials, absolute sibling paths, vendored drift, and unrelated changes.
5. Check phase boxes only after implementation and verification.
6. Commit one focused green epic using `roadmap001 - epic N - <outcome>` and an informative body.

Epics execute in dependency order. Exploration may occur ahead of the current epic, but later work must not be declared complete before its dependencies.

---

## Epic 1 — Native Foundation, Provenance, and Reproducible Quality Gate

**Objective:** Establish the standalone Elixir/Rust package, public boundaries, pinned upstream provenance, embedded-safety rules, and the quality gate before running Corrosion.

### Phases

1. **Define the public boundary:** replace generated hello-world code with documented module, configuration, node, value, result, commit, error, and diagnostics boundaries; state eventual-consistency and no-direct-write rules.
2. **Bootstrap Rustler:** create the native Rust crate, pin toolchains and dependencies, load a minimal NIF, and verify successful and translated-error calls.
3. **Pin Corrosion provenance:** choose and record the exact upstream revision, license set, supported CR-SQLite targets, vendoring/fork strategy, and a reviewable policy limiting local changes to embedding seams.
4. **Establish embedded process-safety rules:** document owner threads, Tokio ownership, dirty scheduling, panic containment, command bounds, signal/process-control prohibitions, resource destruction, and unrecoverable-shutdown behavior.
5. **Create the QA command:** add executable `bin/qa_check.sh` with deterministic Elixir and Rust format, compile/check, lint, test, source-audit, and no-absolute-sibling-path stages.
6. **Add isolated test foundations and ADRs:** create temporary database/network helpers, native resource counters, child-BEAM fixtures, and ADRs for native embedding, write ownership, source provenance, and deferred APIs.
7. **Pass the epic gate:** run `bin/qa_check.sh`, verify every Epic 1 criterion, review the focused diff, and prepare the green epic commit.

### Deliverables

- Loadable Rustler skeleton and pinned native toolchain.
- Auditable Corrosion provenance and embedding policy.
- Public/lifecycle contracts and one authoritative QA command.

### Acceptance Criteria

- A test crosses the Elixir/Rust boundary and a translated error cannot crash the VM.
- The package builds without depending on an absolute path or sibling application.
- Embedded safety and eventual-consistency boundaries are explicit.
- The QA command passes from a clean scaffold.
- No Corrosion agent, SQLite database, network listener, or production SQL behavior is started yet.

---

## Epic 2 — Client-API-Free Embedded Corrosion Core

**Objective:** Adapt the pinned Corrosion source into a Rust library runtime that starts synchronization and SQLite services without HTTP or process-level assumptions.

### Phases

1. **Establish the embedded source subtree:** import the minimum pinned Corrosion workspace needed by the package, preserve licenses, record local differences, and make vendored drift mechanically visible.
2. **Extract the store service:** move reusable query and broadcastable transaction behavior out of HTTP-specific modules without changing timestamps, bookkeeping, CR-SQLite change extraction, commit, or broadcast semantics.
3. **Make client APIs optional:** allow configuration and agent startup without HTTP, PostgreSQL, admin, telemetry, Consul, or template listeners while retaining QUIC peer networking.
4. **Add an embedded runtime handle:** implement programmatic start, readiness, fatal-state observation, cancellation, task ownership, and shutdown using non-signal tripwires.
5. **Remove process-global assumptions:** isolate or disable global task waiting, signal behavior, allocators, tracing installation, metrics listeners, and other executable-owned state on embedded paths.
6. **Verify the Rust core:** test standalone local SQL, broadcast generation, no-op writes, schema application, task failure propagation, clean shutdown, and absence of client-facing sockets.
7. **Pass the epic gate:** run `bin/qa_check.sh`, verify every Epic 2 criterion, review the embedding patch set, and prepare the green epic commit.

### Deliverables

- Programmatically startable embedded Corrosion core.
- Reusable store API preserving Corrosion write semantics.
- No-HTTP configuration and explicit task/lifecycle handle.

### Acceptance Criteria

- Embedded Rust tests start a local Corrosion replica with only its QUIC endpoint.
- Local writes produce booked broadcastable versions through the extracted store service.
- Shutdown is programmatic and does not depend on OS signals or process exit.
- Replication and conflict algorithms remain inherited rather than rewritten.

---

## Epic 3 — Rustler Resource and OTP Lifecycle

**Objective:** Own the embedded Corrosion runtime safely from Elixir through a narrow NIF resource and supervised process.

### Phases

1. **Implement the native owner:** start one dedicated OS thread and multi-thread Tokio runtime, construct the embedded agent there, and expose explicit startup readiness or failure.
2. **Define configuration marshalling:** validate paths, schema sources, cache limits, bind/advertise endpoints, bootstrap, transport security, timeouts, and queue limits before native startup.
3. **Build the bounded command seam:** route calls through bounded channels, dirty scheduling or managed completion, caller timeouts, rejection after close, and stable tagged errors.
4. **Implement resource ownership:** tie the resource to one Elixir owner, request cancellation on owner death, provide destructor fallback, prevent duplicate path/address ownership, and expose native counters.
5. **Add OTP supervision:** implement `Corrosionex.Node`, child specs, Registry-compatible naming, readiness, status, explicit stop/close, and clear restart behavior.
6. **Exercise lifecycle failures:** test invalid config, port/path collision, partial startup, owner death, repeated close, supervisor restart, application shutdown, and resource convergence without sleeps.
7. **Pass the epic gate:** run `bin/qa_check.sh`, verify every Epic 3 criterion, review the native lifetime diff, and prepare the green epic commit.

### Deliverables

- Opaque Rustler resource with a dedicated native owner/runtime.
- Supervised `Corrosionex.Node` lifecycle.
- Bounded startup, command, close, and failure contracts.

### Acceptance Criteria

- An Elixir supervisor can start, observe, stop, and restart a native replica.
- No normal BEAM scheduler hosts long-running Corrosion work.
- Owner death and failed startup converge to resource baselines.
- Duplicate database/address ownership is rejected deterministically.

---

## Epic 4 — Typed SQL, Transactions, Streaming Reads, and Schema

**Objective:** Present a safe SQLite-like Elixir API while ensuring every mutation remains a Corrosion mutation and every result is bounded.

### Phases

1. **Define SQLite values and results:** support null, integer, real, text, and explicit blob values; validate positional/named parameters; preserve columns, rows, changes, actor IDs, and database versions.
2. **Implement bounded queries:** execute read-only statements through Corrosion's read pool with row, byte, SQL-size, parameter, and timeout limits plus stable interruption errors.
3. **Implement pull-based query streams:** expose bounded batches with explicit cursor ownership, caller/owner cancellation, early-halt cleanup, and no whole-result materialization.
4. **Implement broadcastable writes:** execute one mutating statement through the extracted timestamp/bookkeeper/commit/broadcast path and return a local commit descriptor.
5. **Implement statement-list transactions:** execute a validated ordered list atomically through one Corrosion transaction, roll back on any failure, and emit at most one local database version.
6. **Expose additive schema management:** apply/reload schema files and explicit schema SQL using Corrosion constraints, with deterministic errors for unsupported unique, foreign-key, and destructive changes.
7. **Pass the epic gate:** test types, bounds, cancellation, local read-your-write, rollback, broadcast versions, schema constraints, and run the green QA gate before commit.

### Deliverables

- `query`, `stream`, `execute`, and statement-list `transaction` APIs.
- Typed values, stable results/errors, and local commit descriptors.
- Additive schema application through Corrosion.

### Acceptance Criteria

- External callers cannot obtain a writable SQLite handle.
- Every successful mutation is booked, committed, and scheduled for broadcast.
- Failed transactions commit and broadcast nothing.
- Large reads use bounded pull-based batches and clean up after early halt.
- Corrosion schema constraints are documented and enforced.

---

## Epic 5 — Real Cluster Formation and Eventual Convergence

**Objective:** Prove that independently running BEAM applications discover peers and converge through Corrosion's real SWIM/QUIC protocol.

### Phases

1. **Complete peer configuration:** expose bind, advertised and client addresses, static/DNS bootstrap, member/cluster identity, MTU/GSO, compression, TLS, and mTLS with validation and redaction.
2. **Expose membership and health:** provide actor identity, addresses, members, membership state, gaps, queue/lag indicators, fatal state, and bounded manual synchronization controls.
3. **Build independent-BEAM fixtures:** launch isolated BEAM OS processes with unique files/endpoints and use control RPC only for setup/assertions, never replication traffic.
4. **Prove normal convergence:** verify one-node operation, two/three-node formation, bidirectional writes, local reads, multi-statement propagation, and bounded eventual equality.
5. **Prove conflict semantics:** generate concurrent same-row/same-column updates, assert deterministic convergence, and document owner-keyed rows and complete-state republication.
6. **Prove churn and recovery:** exercise late join, stopped/restarted node, fresh database identity, temporarily unreachable peer, healed connectivity, DNS/static bootstrap changes, and anti-entropy catch-up.
7. **Pass the epic gate:** run `bin/qa_check.sh`, verify every Epic 5 criterion and real-transport fact, review the conformance diff, and prepare the green epic commit.

### Deliverables

- Complete safe peer configuration.
- Membership/health APIs.
- Real multi-BEAM QUIC convergence and churn suite.

### Acceptance Criteria

- Database changes travel only through Corrosion QUIC, not Erlang distribution or a client API.
- Healthy reachable nodes converge after independent writes and after recovery.
- Concurrent conflict tests converge to the pinned CR-SQLite result.
- Fresh and returning nodes catch up without manual database copying.
- TLS secrets and keys are absent from inspected config, errors, logs, and telemetry.

---

## Epic 6 — Operational Safety, Recovery, Capacity, and Coexistence

**Objective:** Make in-process operation diagnosable and bounded, and document/rehearse the failure cases made more consequential by sharing the BEAM process.

### Phases

1. **Add safe diagnostics and telemetry:** expose bounded-cardinality events and snapshots for lifecycle, commands, SQL duration, versions, members, gaps, lag, queues, tasks, pools, sockets, and failures without SQL values or secrets.
2. **Implement watchdog and fatal policy:** monitor native runtime progress and critical tasks, surface stalls/fatal database errors, reject unsafe restart, and provide an application-controlled stop-BEAM policy for unrecoverable native state.
3. **Harden overload behavior:** test bounded command queues, write serialization, query pool exhaustion, SQL interruption, gossip backpressure, disk/read-only errors, and caller cancellation.
4. **Add backup and reseed primitives:** expose safe checkpoint/backup, stopped-only restore, cluster-ID handling, actor identity policy, and explicit reseed documentation without promising online destructive migration.
5. **Certify repeated and multi-instance lifecycle:** measure one and several named replicas per BEAM, enforce path/port isolation, tune cache defaults for embedded use, and publish a conservative supported envelope.
6. **Verify native coexistence and portability:** test symbol visibility beside other SQLite NIFs, scan exported symbols and linked libraries, verify target-specific CR-SQLite loading, and run thread/FD/socket/temp-artifact soak tests.
7. **Pass the epic gate:** run `bin/qa_check.sh`, verify every Epic 6 criterion, review diagnostics and native audit output, and prepare the green epic commit.

### Deliverables

- Telemetry, diagnostics, watchdog, and honest fatal-state policy.
- Backup/reseed lifecycle.
- Measured resource envelope and native coexistence audit.

### Acceptance Criteria

- Overload returns bounded errors rather than unbounded memory growth or normal-scheduler blockage.
- Unrecoverable native state is visible and never replaced by a second unsafe writer.
- Backup/restore/reseed drills preserve documented identity and cluster boundaries.
- Repeated lifecycle and the certified multi-instance envelope return resources to baseline.
- Corrosionex loads beside supported native SQLite libraries without symbol or file ownership collisions.

---

## Epic 7 — Contract Stabilization, Documentation, Packaging, and Initial Release

**Objective:** Produce a stable, independently consumable `0.1.0` package with verified source and precompiled native builds.

### Phases

1. **Stabilize the public contract:** review names, configuration, defaults, result/error shapes, limits, lifecycle, consistency claims, deprecations, and application start behavior without expanding scope.
2. **Complete executable documentation:** cover installation, supervision, schemas, reads/writes/transactions/streams, row ownership, bootstrap/TLS, health, recovery, tuning, limitations, and troubleshooting with tested examples.
3. **Finish security, license, and provenance material:** document the native trust boundary, NIF crash implications, network security, credential redaction, Apache/third-party licenses, pinned source, local modifications, and vulnerability process.
4. **Build the release matrix:** create source builds and precompiled NIFs for Linux x86-64, Linux ARM64, and Apple Silicon macOS with pinned toolchains, embedded CR-SQLite assets, stripped exports, checksums, and smoke tests.
5. **Verify clean consumers:** test source-build and no-Rust precompiled consumers from clean temporary Mix projects and releases, including another SQLite NIF, without sibling paths or cached native artifacts.
6. **Run full release conformance:** execute QA, documentation, package-content, repeated-install, multi-BEAM, fault, recovery, capacity, and artifact verification; fix every failure and rerun affected complete gates.
7. **Pass the final epic gate:** synchronize version/changelog/docs/checksums, verify all deferred boundaries, run `bin/qa_check.sh` from a clean checkout, and prepare the `0.1.0` release commit.

### Deliverables

- Stable documented Elixir API and operational contract.
- Source-build and precompiled native artifact pipeline.
- Release-ready Hex package contents, checksums, licenses, and changelog.

### Acceptance Criteria

- Every documented example runs in automated tests.
- Clean source and precompiled consumers start a replica and execute local SQL.
- Supported artifacts pass native loading, CR-SQLite, lifecycle, and convergence smoke tests.
- Package contents have no executable, absolute sibling path, credential, build cache, or unrelated consuming-application reference.
- Documentation clearly states eventual-consistency, SQL/schema, lifecycle, platform, and native-crash limitations.

---

## 8. Epic Dependency Order

```text
Epic 1: package foundation, provenance, and QA
   ↓
Epic 2: client-API-free embedded Corrosion core
   ↓
Epic 3: Rustler resource and OTP lifecycle
   ↓
Epic 4: typed SQL, transactions, streams, and schema
   ↓
Epic 5: real cluster formation and convergence
   ↓
Epic 6: operations, recovery, capacity, and coexistence
   ↓
Epic 7: contract, documentation, packaging, and release
```

## 9. Initial Technical Direction

Exact versions are pinned during implementation and must be validated together. The intended stack is:

- Rustler for NIF loading, resources, term encoding, dirty scheduling, and precompiled artifacts.
- A dedicated Rust owner thread containing a multi-thread Tokio runtime.
- The pinned Corrosion workspace for agent, store, schema, CR-SQLite, Foca/SWIM, Quinn/QUIC, and synchronization behavior.
- Bounded Rust channels for the Elixir/native command seam and cancellation.
- OTP `GenServer`, `Supervisor`, and optional Registry naming for lifecycle ownership.
- `:telemetry` for application-owned metrics integration; no native Prometheus listener.
- Child BEAMs for process-fatal, clean-consumer, and real-network conformance tests.

The Corrosion source must be self-contained within a clean Corrosionex build. Development may use a temporary local Cargo patch while preparing the pinned subtree, but no committed package, QA path, or release may depend on `/Users/...`, `../corrosion`, or another machine-specific checkout.

## 10. Definition of Initial Success

Corrosionex is initially successful when an ordinary Elixir application can install one dependency and, inside one BEAM OS process:

- supervise an embedded Corrosion replica without launching an executable or client API;
- create/apply a supported CRR schema;
- perform bounded local SQLite reads and broadcastable writes/transactions;
- run alone when no peers exist;
- discover configured peers and converge over real QUIC when they appear;
- stop, restart, back up, restore, and reseed according to an explicit lifecycle;
- observe members, health, gaps, queues, native resources, and fatal state;
- survive tested churn, conflict, overload, and owner-lifecycle cases within documented limits; and
- build from source or load a verified precompiled NIF on the supported target matrix.
