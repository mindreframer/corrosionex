#!/usr/bin/env python3
"""Verify the pinned Corrosion snapshot and embedding-only patch boundary."""

from __future__ import annotations

import hashlib
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
VENDOR = ROOT / "native/vendor/corrosion"

MODIFIED = {
    "Cargo.lock",
    "Cargo.toml",
    "crates/corro-agent/src/agent/mod.rs",
    "crates/corro-agent/src/agent/run_root.rs",
    "crates/corro-agent/src/agent/setup.rs",
    "crates/corro-agent/src/api/public/mod.rs",
    "crates/corro-agent/src/lib.rs",
    "crates/corro-types/src/config.rs",
}
ADDED = {
    "crates/corro-agent/src/embedded.rs",
    "crates/corro-agent/src/store.rs",
    "crates/corro-agent/tests/embedded.rs",
    "PATCHES.md",
    "THIRD_PARTY.md",
    "UPSTREAM.sha256",
    "UPSTREAM.toml",
}
IGNORED_PARTS = {"target", ".git"}


def digest(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fail(message: str) -> None:
    print(f"vendor audit: {message}", file=sys.stderr)
    raise SystemExit(1)


manifest: dict[str, str] = {}
for line in (VENDOR / "UPSTREAM.sha256").read_text().splitlines():
    expected, relative = line.split("  ", 1)
    manifest[relative] = expected

for relative, expected in manifest.items():
    path = VENDOR / relative
    if not path.is_file():
        fail(f"upstream file removed without authorization: {relative}")
    if relative not in MODIFIED and digest(path) != expected:
        fail(f"unrecorded drift: {relative}")

current = {
    path.relative_to(VENDOR).as_posix()
    for path in VENDOR.rglob("*")
    if path.is_file() and not IGNORED_PARTS.intersection(path.parts)
}
unknown = current - set(manifest) - ADDED
if unknown:
    fail("unrecorded added files: " + ", ".join(sorted(unknown)))

metadata = (VENDOR / "UPSTREAM.toml").read_text()
if 'revision = "04e9bf2cb7de8516d0ae7631c3e7809601b0b7f5"' not in metadata:
    fail("unexpected upstream revision")
artifacts = re.findall(
    r'\[crsqlite\."([^"]+)"\]\npath = "([^"]+)"\nsha256 = "([0-9a-f]{64})"',
    metadata,
)
if len(artifacts) != 4:
    fail("incomplete CR-SQLite artifact inventory")
for target, relative, expected in artifacts:
    if digest(VENDOR / relative) != expected:
        fail(f"CR-SQLite checksum mismatch for {target}")

embedded_sources = [
    VENDOR / "crates/corro-agent/src/embedded.rs",
    VENDOR / "crates/corro-agent/src/store.rs",
    VENDOR / "crates/corro-agent/src/agent/run_root.rs",
    VENDOR / "crates/corro-agent/src/agent/setup.rs",
]
forbidden = ["std::process::exit", "std::process::abort", "Command::new", "new_signals("]
for path in embedded_sources:
    source = path.read_text()
    for token in forbidden:
        if token in source:
            fail(f"forbidden embedded process behavior {token!r} in {path.relative_to(ROOT)}")

print("vendor provenance and embedding patch audit passed")
