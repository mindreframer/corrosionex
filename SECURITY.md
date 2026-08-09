# Security policy

Report vulnerabilities privately through the repository security advisory facility at `https://github.com/mindreframer/corrosionex/security/advisories/new`. Do not open a public issue or include production keys, SQL values, or database files. Maintainers will acknowledge a report, assess affected supported versions, and coordinate a fix and disclosure.

Corrosionex runs native Rust, SQLite, CR-SQLite, and network protocol code inside the BEAM. Memory unsafety or a native abort can terminate or corrupt the VM; supervision is not an isolation boundary. Use a disposable application instance, least filesystem privilege, unique engine-owned database files, authenticated TLS on untrusted networks, and normal host/container isolation.

Plaintext transport is accepted only when explicitly configured for a trusted encrypted overlay. TLS key paths and credentials are redacted from inspection, errors, telemetry, and normal logs. Corrosionex opens only its QUIC peer endpoint.

Supported versions receive fixes on the latest 0.1.x line. Rust, Cargo, Hex, Corrosion, CR-SQLite, SQLite, Quinn/Rustls, and transitive dependency advisories are reviewed before releases; exact source and toolchain versions are documented in `docs/provenance.md`. Release NIFs are built from an exact tag, attested, and checksum-verified as described in `docs/release.md`. A checksum proves artifact identity, not native-code safety.
