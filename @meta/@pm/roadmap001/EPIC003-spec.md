# EPIC003 Spec: Rustler Resource and OTP Lifecycle

## Purpose

Expose the embedded Rust core to Elixir through an opaque owner-aware resource and supervise it with explicit startup, readiness, command, failure, and shutdown semantics.

## Reference Inputs

- Roadmap: `@meta/@pm/ROADMAP001.md`
- EPIC001 native process-safety and public-boundary contracts
- EPIC002 embedded Rust handle, non-signal lifecycle, task ownership, and fatal-state reporting
- Rustler resource, process-monitor, dirty-scheduler, and NIF upgrade conventions
- OTP Supervisor, GenServer, Registry, application shutdown, and owner-death behavior

## Scope

In scope:

- one dedicated native owner thread and multi-thread Tokio runtime per live replica
- opaque Rustler resource and stable minimal NIF lifecycle calls
- validated Elixir-to-Rust startup configuration
- bounded command queue and call completion/error behavior
- owner monitoring, destructor cancellation fallback, and native resource counters
- canonical path and bind-address ownership guards
- `Corrosionex.Node` GenServer, child specification, names, readiness, status, stop, and close
- deterministic lifecycle, owner-death, failed-start, and supervision tests

Out of scope:

- SQL query/write/transaction/schema public operations
- cluster membership and convergence APIs beyond lifecycle readiness facts
- arbitrary backend behavior or a Port implementation
- silently detaching or replacing an unjoinable runtime
- hot code upgrade of a running native Corrosion agent

## Native Ownership Contract

A `Corrosionex.Node` process owns one native resource. Native startup creates a dedicated OS thread; that thread constructs and owns a multi-thread Tokio runtime and the EPIC002 embedded handle. Setup reports either complete readiness or a contextual failure before the Elixir node becomes ready.

NIF calls do not run the agent directly. They submit bounded commands and wait only through dirty scheduling or a managed asynchronous completion mechanism. Calls have validated deadlines, caller exits do not leak native work, and closing state rejects new commands.

Explicit close is idempotent and performs the bounded embedded shutdown before joining the owner thread. Resource destruction and owner death request cancellation without blocking a normal scheduler. A timed-out native shutdown is unrecoverable state: the path/address reservation remains held, status reports the failure, and ordinary OTP restart must not create a second writer against it.

## Acceptance Criteria

- The NIF starts an EPIC002 agent only on a dedicated native owner thread.
- Startup returns explicit ready facts or a stable error; partially constructed resources are reclaimed.
- Configuration rejects invalid paths, endpoints, limits, TLS combinations, and duplicate ownership before unsafe startup.
- Command capacity and timeouts are bounded and observable.
- `Corrosionex.Node` starts under a supervisor and supports registered names.
- Stop/close is idempotent and prevents later commands.
- Owner death requests native cancellation even when `terminate/2` is skipped.
- Invalid startup, owner death, repeated close, and normal supervisor restart return resources to baseline.
- Unrecoverable shutdown cannot create a duplicate writer.

## Test Strategy

- Use unique paths and dynamic endpoints for every lifecycle test.
- Coordinate startup, command saturation, shutdown, and task completion through explicit test barriers.
- Kill owner processes with reasons that do and do not invoke ordinary cleanup, then inspect native counters.
- Exercise supervisor restart only after confirmed native shutdown.
- Cause path/address collisions and concurrent starts deterministically.
- Run unjoinable-runtime policy tests in disposable child BEAMs.
- Compare OS thread, FD, socket, and native resource observations after quiescence.

## Quality Bar

- No long-running setup, command, or close work runs on a normal BEAM scheduler.
- Native state has one clear owner and no use-after-close path.
- Resource destruction is safe when explicit close is missed.
- Failures are data and supervisor signals, not VM crashes or silently lost Tokio tasks.
- Lifecycle tests avoid arbitrary sleeps and shared mutable fixtures.
- `bin/qa_check.sh` is green before the epic commit.
