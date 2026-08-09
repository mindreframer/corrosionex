# Embedded native safety contract

Corrosionex is one BEAM process plus a loadable shared library. Embedded code never starts a Corrosion executable, Port, HTTP/PostgreSQL/admin/metrics listener, and never installs signal handlers, a global allocator, or a global tracing subscriber.

Each live replica is owned by one dedicated OS thread. That thread creates and drops a multi-thread Tokio runtime and the Corrosion agent. Long setup, SQL, and shutdown work is submitted through a bounded command channel; NIF waits use dirty scheduling or message completion. SQL size, parameters, statement count, rows, bytes, batches, queue depth, and deadlines are validated.

Every callable NIF boundary contains panic. Critical Tokio tasks are owned and failures become fatal state. The Elixir owner is monitored; owner death requests cancellation. Explicit close rejects new work, trips programmatic cancellation, closes cursors and subscriptions, waits within a configured bound, closes pools and QUIC endpoints, and joins the owner thread. Resource destruction is a cancellation fallback, not the normal close path.

Close is idempotent. If the owner thread cannot join by its deadline, state is `:unrecoverable`; path and bind reservations remain held. Corrosionex does not claim an OTP restart can kill a stuck native thread and does not start a replacement writer. An application may elect to stop its disposable BEAM.

Embedded code must not call process exit, abort, fork, daemonization, or equivalent process-control behavior. It must not expose a writable SQLite connection. All mutations follow Corrosion's timestamp, bookkeeper, local-change extraction, commit, bookkeeper update, and broadcast sequence.
