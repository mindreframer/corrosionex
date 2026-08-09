# Replica lifecycle

A `Corrosionex.Node` GenServer owns one opaque native resource. Native startup creates a dedicated named OS owner thread; that thread creates a two-worker multi-thread Tokio runtime and starts the client-API-free Corrosion core. `start_link/1` returns only after SQLite/CR-SQLite and the UDP/QUIC peer endpoint are ready.

```elixir
config = %Corrosionex.Config{
  path: "/var/lib/my_app/metadata.db",
  bind: "0.0.0.0:4001",
  advertise: "10.0.0.12:4001",
  trusted_overlay: true
}

children = [{Corrosionex.Node, config}]
Supervisor.start_link(children, strategy: :one_for_one)
```

Use `trusted_overlay: true` only when peer packets already travel over a trusted encrypted overlay. Otherwise provide `tls: %{cert_file: ..., key_file: ..., ca_file: ...}`; mTLS client paths must be paired. Inspection redacts the complete TLS map.

`Corrosionex.Node.status/2` returns explicit readiness/fatal state. `close/2` is idempotent and waits for programmatic tripwire cancellation, task quiescence, pool/socket closure, Tokio destruction, and owner-thread join. Abrupt GenServer death is observed by a NIF resource monitor and requests the same cancellation path. The resource destructor is a final non-blocking fallback.

Fixed peer addresses and canonical database paths are reserved per BEAM. Duplicate starts fail with `:already_open`; kernel bind collisions and partial startup release all constructed resources. Dynamic port `0` is safe for tests and reports the actual bound endpoint in status.

A shutdown that exceeds its native deadline returns `:unrecoverable`. Do not interpret a supervisor restart as a way to kill native code or open a second writer. Stop the disposable BEAM according to application policy. For a normal supervised restart, terminate the child, await native counters/quiescence, and restart it; `Supervisor.terminate_child/2` followed by `restart_child/2` performs that sequence.
