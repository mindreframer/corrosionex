# Security policy

Report vulnerabilities privately through the repository security advisory facility. Do not include production keys, SQL values, or database files.

Corrosionex runs native Rust, SQLite, CR-SQLite, and network protocol code inside the BEAM. Memory unsafety or a native abort can terminate or corrupt the VM; supervision is not an isolation boundary. Use a disposable application instance, least filesystem privilege, unique engine-owned database files, authenticated TLS on untrusted networks, and normal host/container isolation.

Plaintext transport is accepted only when explicitly configured for a trusted encrypted overlay. TLS key paths and credentials are redacted from inspection, errors, telemetry, and normal logs. Corrosionex opens only its QUIC peer endpoint.

Supported versions receive fixes on the latest 0.1.x line. Dependency and vendored-source advisories are reviewed before releases; exact source and toolchain versions are documented in `docs/provenance.md`.
