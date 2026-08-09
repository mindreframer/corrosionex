# EPIC005 Plan: Real Cluster Formation and Eventual Convergence

## Progress

- [ ] Phase 5.1: Complete validated/redacted bind, advertise, client, bootstrap, identity, transport, compression, TLS, and mTLS configuration.
- [ ] Phase 5.2: Expose actor, cluster, members, membership state, gaps, queue/lag, fatal state, and bounded sync diagnostics.
- [ ] Phase 5.3: Build isolated independent-BEAM fixtures whose database traffic uses real kernel UDP/QUIC only.
- [ ] Phase 5.4: Prove standalone operation, two/three-node formation, bidirectional writes, transaction propagation, and eventual equality.
- [ ] Phase 5.5: Prove deterministic concurrent conflict convergence and document owner-keyed complete-state republication.
- [ ] Phase 5.6: Prove late join, preserved restart, fresh identity, temporary unreachability, healing, bootstrap refresh, and anti-entropy catch-up.
- [ ] Phase 5.7: Pass the epic gate, verify real transport facts and every convergence criterion, and prepare the focused commit.

## Implementation Steps

1. Finish public/native peer configuration and validation, require an explicit trusted-overlay choice for plaintext, and redact certificate/key-sensitive values everywhere observable.
2. Add bounded local status/member/health/sync calls backed by Corrosion state without introducing an admin listener.
3. Create child-BEAM harnesses with unique database/schema directories and endpoints; use Erlang RPC only to control and inspect local APIs.
4. Test one node and connected two/three-node clusters, write from every origin, propagate statement-list transactions, and await bounded query equality with diagnostics.
5. Issue deliberate concurrent same-cell changes, verify all orders converge to the pinned result, and add tested owner-row/full-state usage documentation.
6. Start late peers, restart preserved peers, delete/recreate one local DB, isolate/heal connectivity, refresh static/DNS bootstrap, and verify anti-entropy convergence.
7. Run and fix `bin/qa_check.sh`, inspect packet/runtime evidence and secret scans, confirm no control transport carried DB changes, and only then prepare the epic commit.

## Test Isolation Checklist

- [ ] Every child BEAM has a unique node name, cookie, data directory, schema path, and UDP endpoint.
- [ ] Test teardown reaps all child processes and owned files even after assertion failure.
- [ ] Readiness/convergence uses bounded polling with status/member/version diagnostics, not fixed sleeps.
- [ ] Normal scenarios avoid write conflicts by assigning row ownership explicitly.
- [ ] Conflict scenarios synchronize their partition/write/heal boundaries explicitly.
- [ ] TLS fixtures are test-only, unique where needed, and never printed unredacted.
- [ ] Assertions prove no shared database file or Erlang message transports changes.

## Quality Gate

- [ ] Peer configuration, security validation, and secret-redaction tests pass.
- [ ] Membership/health/sync APIs return stable bounded data.
- [ ] Standalone and two/three-BEAM convergence suites pass over real QUIC.
- [ ] Conflict, late-join, preserved/fresh restart, isolation/healing, and catch-up tests pass.
- [ ] Owner-oriented data-model documentation is executable and accurate.
- [ ] `bin/qa_check.sh` is green and the diff adds no consensus, business placement, or client server.
- [ ] Commit title and informative body follow the commit rule.

## Commit Rule

Run:

```sh
bin/qa_check.sh
```

Only if it passes and all Epic 5 criteria are complete, create one focused commit using `roadmap001 - epic 5 - prove real cluster convergence`. The body must summarize peer/security configuration, membership diagnostics, real multi-BEAM transport, conflict semantics, churn/catch-up behavior, and QA evidence. Do not commit flaky or control-plane-assisted convergence tests.
