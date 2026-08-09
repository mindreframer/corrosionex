# ADR 0002: Corrosion owns writable SQL

**Status:** accepted

No public or native API returns a writable SQLite connection. Mutations are accepted only as one statement or a bounded ordered statement list and run through Corrosion's timestamp, prioritized writer, bookkeeper, local-change extraction, commit, state update, and broadcast path. Reads use Corrosion-owned read-only pool connections. This preserves replication correctness and excludes Ecto/Exqlite direct access.
