# EPIC003 Plan: Rustler Resource and OTP Lifecycle

## Progress

- [x] Phase 3.1: Implement the dedicated native owner thread, Tokio runtime, embedded agent startup, and readiness result.
- [x] Phase 3.2: Define and validate path, schema, cache, endpoint, bootstrap, security, timeout, queue, and resource configuration marshalling.
- [x] Phase 3.3: Build the bounded native command and completion seam with dirty scheduling, deadlines, cancellation, and stable errors.
- [x] Phase 3.4: Add owner monitoring, destructor fallback, duplicate path/address guards, closing-state rejection, and native counters.
- [x] Phase 3.5: Implement supervised `Corrosionex.Node` startup, naming, readiness, status, stop, close, and restart behavior.
- [x] Phase 3.6: Test invalid/partial startup, collisions, owner death, repeated close, supervisor/application shutdown, and resource convergence.
- [x] Phase 3.7: Pass the epic gate, verify every lifetime invariant, and prepare the focused commit.

## Implementation Steps

1. Build a native resource whose owner thread constructs the Tokio runtime and EPIC002 agent, and report readiness through a one-shot result with complete cleanup on failure.
2. Define Elixir config structs and native decoding for canonical DB paths, schema inputs, cache and queue limits, bind/advertise/bootstrap addresses, TLS, timeouts, and shutdown policy.
3. Route lifecycle/status requests over bounded channels, schedule waiting appropriately, propagate caller deadlines/cancellation, and reject queue overflow with stable errors.
4. Monitor resource ownership, request cancellation from owner-down/destructor paths, guard canonical paths and bind addresses, serialize close, and expose deterministic counters.
5. Add the GenServer and child spec with Registry-compatible names, ready/stopped/fatal states, explicit close, and documented supervisor restart constraints.
6. Exercise startup errors, address/path races, owner kills, close races, repeated lifecycle, application shutdown, and disposable-BEAM unrecoverable paths while asserting counters and OS resources.
7. Run and fix `bin/qa_check.sh`, review every native lifetime path and scope boundary, and only then prepare the epic commit.

## Test Isolation Checklist

- [x] Every node owns a unique canonical DB path and dynamically allocated peer endpoint.
- [x] Start/stop race tests use barriers and counters rather than sleeps.
- [x] Owner-death tests do not rely on `terminate/2` running.
- [x] Child-BEAM failure tests always reap the OS process and temporary files.
- [x] Native counters distinguish constructing, running, closing, failed, and destroyed resources.
- [x] Thread/FD/socket checks occur only after explicit quiescence signals.
- [x] Tests never start HTTP, PostgreSQL, admin, or metrics listeners.

## Quality Gate

- [x] Dedicated owner-thread and Tokio runtime facts are verified.
- [x] Config, command bounds, timeouts, queue overflow, and stable-error tests pass.
- [x] Owner monitoring, destructor fallback, idempotent close, and duplicate-ownership tests pass.
- [x] OTP supervision and safe restart behavior are covered.
- [x] Failed startup and repeated lifecycle return all tracked resources to baseline.
- [x] `bin/qa_check.sh` succeeds and the diff contains no SQL data API or cluster conformance scope.
- [x] Commit title and informative body follow the commit rule.

## Commit Rule

Run:

```sh
bin/qa_check.sh
```

Only if it passes and all Epic 3 criteria are complete, create one focused commit using `roadmap001 - epic 3 - add supervised native lifecycle`. The body must summarize native ownership, configuration/command bounds, OTP supervision, close/failure policy, and lifecycle verification. Do not commit partial or scheduler-unsafe work.
