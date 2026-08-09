# Corrosion provenance

Corrosionex pins [superfly/corrosion](https://github.com/superfly/corrosion) at commit `04e9bf2cb7de8516d0ae7631c3e7809601b0b7f5` (2026-08-04, “Add command to reload zstd dicts”). The source is Apache-2.0. The minimum self-contained source subtree is stored at `native/vendor/corrosion` and verified by `scripts/audit_vendor.py`; builds never use a sibling checkout.

The pinned `corro-types` crate contains CR-SQLite 0.17-compatible shared objects for:

* `x86_64-unknown-linux-gnu`
* `aarch64-unknown-linux-gnu`
* `aarch64-apple-darwin`

Intel macOS, Windows, and musl are unsupported in 0.1.0. Every artifact checksum is recorded in `native/vendor/corrosion/UPSTREAM.toml` after import.

Local modifications are limited to reusable store extraction, optional client APIs, programmatic lifecycle/task ownership, embedded configuration, observability, and process-safety wiring. CR-SQLite conflict resolution, bookkeeping, wire formats, Foca/SWIM, Quinn/QUIC, broadcast, and anti-entropy algorithms must not change. `native/vendor/corrosion/PATCHES.md` lists every local edit, `THIRD_PARTY.md` inventories dependency licenses, and the vendor audit rejects unrecorded drift.
