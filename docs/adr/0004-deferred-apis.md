# ADR 0004: deferred APIs

**Status:** accepted

ROADMAP001 intentionally excludes a Port backend, executable fallback, HTTP/PostgreSQL/admin listeners, Ecto, callback transactions, subscriptions, causal or linearizable reads, quorum acknowledgements, leases, application placement, and destructive online migrations. Public types do not encode a backend abstraction before a second implementation exists.
