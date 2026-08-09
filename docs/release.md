# Release and artifact verification

The `release native matrix` workflow runs only after source QA is green. It builds NIF ABI 2.15 archives from the exact tagged commit on native Apple Silicon, Linux x86-64, and Linux ARM64 runners with Rust 1.89.0. Every runner executes local CR-SQLite SQL/lifecycle smoke tests before building and attests its artifact. The NIF audit limits exports and checks linked libraries and target-correct CR-SQLite selection.

Tag artifacts are uploaded to the GitHub release first. A dependent job then downloads those published bytes, creates `SHA256SUMS`, uploads it, asks RustlerPrecompiled to generate `checksum-Elixir.Corrosionex.Native.exs` from the published URLs, and runs a disposable no-Cargo consumer. That consumer compiles a Mix release, starts a replica, applies schema, writes, queries, checks coexistence with Exqlite against a disjoint database, and closes. Package docs and content are checked before optional Hex publication.

To verify manually:

```sh
gh release download v0.1.0 --dir /tmp/corrosionex-0.1.0
(cd /tmp/corrosionex-0.1.0 && sha256sum -c SHA256SUMS)
```

On macOS, use `shasum -a 256` to compare each value. RustlerPrecompiled independently verifies the checksum recorded in the package before loading. Checksums are intentionally generated only from already-published binaries, never from an unverified local build.
