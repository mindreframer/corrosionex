# EPIC007 Plan: Contract Stabilization, Documentation, Packaging, and Initial Release

## Progress

- [ ] Phase 7.1: Stabilize public names, config, defaults, limits, results/errors, lifecycle, consistency claims, and compatibility policy.
- [ ] Phase 7.2: Complete executable installation, supervision, schema, SQL, streaming, cluster, security, operations, recovery, tuning, and troubleshooting docs.
- [ ] Phase 7.3: Finish native trust-boundary, network security, license, provenance, local-modification, and vulnerability material.
- [ ] Phase 7.4: Build source and precompiled NIF pipelines for Linux x86-64, Linux ARM64, and Apple Silicon with checksums and target smoke tests.
- [ ] Phase 7.5: Verify clean source-build and clean no-Rust precompiled Mix consumers/releases, including another SQLite NIF.
- [ ] Phase 7.6: Run complete QA, package, docs, repeat-install, multi-BEAM, fault, recovery, capacity, and artifact conformance.
- [ ] Phase 7.7: Synchronize release metadata, pass the final clean gate, and prepare the `0.1.0` release commit.

## Implementation Steps

1. Review and freeze the initial public surface, validation, defaults, limits, result/error terms, supervision/lifecycle states, eventual-consistency language, and compatibility/deprecation policy without adding deferred behavior.
2. Write user guides and tested examples for source/precompiled installation, child specs, schemas, typed SQL, transactions/streams, owner-keyed rows, bootstrap/TLS, health, telemetry, backup/reseed, capacity, limitations, and troubleshooting.
3. Complete SECURITY, LICENSE/NOTICE, vendored provenance/diff, native-crash/process implications, network trust, secret handling, vulnerability reporting, and supported-dependency documentation.
4. Add release automation for the exact supported matrix, embed the correct CR-SQLite assets, minimize exports, smoke-test artifacts, publish candidates, and generate/verify checksums from published bytes.
5. Create disposable source and no-Rust consumers that fetch only package artifacts, build releases, coexist with another SQLite NIF, and exercise start/schema/query/write/status/close.
6. Run every QA, docs, package-content, repeated install, real-cluster, fault, recovery, capacity, symbol/linkage, and artifact gate; fix failures and rerun complete affected gates.
7. Update version, changelog, README, docs, matrices, checksums, and package metadata; inspect the clean final diff; run `bin/qa_check.sh`; and only then prepare the release commit/tag workflow.

## Test Isolation Checklist

- [ ] Documentation examples use unique temporary paths/endpoints and deterministic cleanup.
- [ ] Clean consumers have no access to repository build caches or sibling source paths.
- [ ] No-Rust tests verify Rust/Cargo absence before loading published artifacts.
- [ ] Artifact tests download and checksum published candidate bytes rather than local outputs.
- [ ] Platform jobs use target-correct CR-SQLite assets and inspect actual exports/linkage.
- [ ] Release tests reap child BEAMs, files, sockets, telemetry handlers, and temporary projects.
- [ ] Package and captured logs are scanned for credentials, absolute paths, DB fixtures, and consumer references.

## Quality Gate

- [ ] Public contract review has no unresolved release blocker or undocumented behavior.
- [ ] All guides/examples, docs generation, and package metadata/content checks pass.
- [ ] License, provenance, security, native-risk, and supported-matrix documentation is complete.
- [ ] Every supported source/precompiled target and checksum passes its required smoke tests.
- [ ] Clean source and no-Rust consumers, release build, and SQLite coexistence pass.
- [ ] Full multi-BEAM, lifecycle, fault, recovery, capacity, and artifact conformance is green.
- [ ] Final `bin/qa_check.sh` succeeds from a clean checkout and the release diff is focused.
- [ ] Commit title and informative body follow the commit rule.

## Commit Rule

Run:

```sh
bin/qa_check.sh
```

Only if it passes and all Epic 7 and ROADMAP001 criteria are complete, create one focused commit using `roadmap001 - epic 7 - release embedded Corrosionex 0.1.0`. The body must summarize contract stabilization, documentation/security/provenance, artifact matrix/checksums, clean consumers, and complete conformance evidence. Do not tag, publish, or report success until source, artifacts, checksums, consumers, docs, package, and CI are all verified.
