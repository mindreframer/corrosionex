# EPIC007 Spec: Contract Stabilization, Documentation, Packaging, and Initial Release

## Purpose

Turn the completed embedded Corrosion runtime into a stable, independently consumable `0.1.0` Elixir package with executable documentation, complete provenance/security material, verified source builds, and checksummed precompiled NIFs.

## Reference Inputs

- Roadmap: `@meta/@pm/ROADMAP001.md`
- EPIC001 through EPIC006 contracts, implementation, tests, audits, and measured limits
- Hex package, ExDoc, RustlerPrecompiled, GitHub release, checksum, and no-Rust consumer conventions
- Supported Corrosion/CR-SQLite target artifacts: Linux x86-64, Linux ARM64, and Apple Silicon macOS

## Scope

In scope:

- final public API/default/limit/error/lifecycle/consistency compatibility review
- tested installation, supervision, SQL, schema, streaming, cluster, TLS, diagnostics, recovery, tuning, and troubleshooting documentation
- native trust-boundary, crash, security, license, provenance, and vulnerability documentation
- source-build package and precompiled native artifact pipeline
- artifact symbol/linkage, CR-SQLite, lifecycle, and local/multi-node smoke tests
- clean temporary source-build and no-Rust consumer Mix projects/releases
- package content, docs, changelog, version, checksum, compatibility, and deferred-scope verification

Out of scope:

- Port backend, Ecto, HTTP, PostgreSQL, admin server, subscriptions, callback transactions, causal reads, or remote acknowledgements
- new replication, schema, recovery, or business-policy behavior added only to make a release appear broader
- unsupported platform binaries or unverified universal artifacts
- guarantees beyond the tested eventual-consistency and native lifecycle contracts

## Release Contract

The `0.1.0` public API is stable enough for ordinary application use and documents every important default, limit, result/error shape, lifecycle transition, and consistency caveat. Examples are executable tests. Package metadata and documentation contain no reference to a particular consuming application.

Source builds use pinned Elixir/OTP/Rust/dependency inputs and the package-owned Corrosion source. Precompiled artifacts are built from the exact release commit for the declared target matrix, smoke-tested, published, checksummed from published bytes, and consumed by a clean environment without Rust. Unsupported targets fall back to an explicit source-build path or fail clearly; they never download a mismatched artifact.

The package contains a NIF and embedded CR-SQLite assets but no Corrosion executable. Native exports are minimized. Licenses, upstream revision, local modifications, checksums, security implications, and supported platform/toolchain matrix are complete.

## Acceptance Criteria

- Public names, defaults, limits, result/error shapes, lifecycle, and consistency claims are reviewed and tested.
- Every documentation example executes automatically.
- Installation and operation require no sibling checkout, executable, Port, HTTP API, or machine-specific absolute path.
- License/provenance/security documents cover Corrosion, CR-SQLite, native dependencies, NIF risk, network security, and local patches.
- Source builds pass from a clean checkout on the supported toolchain matrix.
- Published precompiled artifacts match the exact release commit and pass load, local SQL, CR-SQLite, close, and representative convergence smoke tests.
- Checksums are generated from published artifacts and verified by clean consumers.
- A clean no-Rust consumer builds a Mix release and starts/stops Corrosionex.
- Package contents exclude credentials, caches, temporary databases, executable binaries, and consuming-application references.
- Documentation states unsupported SQL/schema/consistency/platform and unrecoverable-native-failure boundaries plainly.

## Test Strategy

- Run docs examples as doctests or deterministic integration tests.
- Build package archives and inspect every included path, license, native asset, and metadata field.
- Build source in clean temporary environments without sibling paths or existing Cargo target caches.
- Download published candidate artifacts, verify checksums, and test in clean no-Rust Mix projects.
- Run platform smoke tests for NIF load, SQLite/CR-SQLite, start/query/write/close, exports/linkage, and one representative peer convergence path where CI permits.
- Repeat install/build/release tests to expose cache-dependent behavior.
- Execute the complete QA and multi-BEAM suite from the final release commit.

## Quality Bar

- Release claims never exceed tested behavior.
- Native artifacts are reproducible enough to trace to source, target, toolchain, and checksum.
- No-Rust consumers exercise the actual published artifacts, not local build output.
- Documentation is sufficient to deploy securely and recover without reading implementation source.
- Deferred features remain explicitly deferred rather than stubbed or partially exposed.
- `bin/qa_check.sh` is green from the final clean checkout before release.
