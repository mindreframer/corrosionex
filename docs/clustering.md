# Peer formation and eventual convergence

Each replica binds exactly one UDP/QUIC peer endpoint. `advertise` must be routable by peers; `client_bind` controls outgoing QUIC sockets. `bootstrap` entries may be socket addresses or DNS names (optionally with Corrosion's explicit resolver syntax). Bootstrap is only a discovery anchor. A node with no reachable anchor remains a writable standalone replica.

```elixir
%Corrosionex.Config{
  path: "/var/lib/app/metadata.db",
  bind: "0.0.0.0:4001",
  advertise: "10.0.0.12:4001",
  client_bind: "0.0.0.0:0",
  bootstrap: ["metadata.internal:4001"],
  cluster_id: 7,
  trusted_overlay: true,
  max_mtu: 1280,
  disable_gso: false,
  compression: true,
  compression_level: 3
}
```

Plaintext requires `trusted_overlay: true` and is intended only for an already encrypted trusted overlay. Otherwise configure Corrosion TLS; optional paired client certificate/key paths enable mTLS. Certificate/key configuration is wholly redacted from inspection and never appears in diagnostics or telemetry.

`Corrosionex.Node.status/2` returns the local actor and cluster identities, actual peer endpoint, bounded known-member snapshots, gap count, queue/lag summaries, critical-task state, and fatal state. It does not start an admin listener. `Corrosionex.synchronize/2` asks SWIM to rejoin; Corrosion's normal broadcast and anti-entropy loops still decide synchronization work and no remote acknowledgement is implied.

## Data-model guidance

Prefer one stable owner ID per row. A node should periodically republish its complete current row rather than emitting business-event deltas. This minimizes intentional conflicts and repairs missed writes naturally:

```sql
CREATE TABLE service_presence (
  owner_id TEXT NOT NULL PRIMARY KEY,
  address TEXT,
  capacity INTEGER NOT NULL DEFAULT 0,
  revision INTEGER NOT NULL DEFAULT 0
);
```

Concurrent writes to one CRR cell resolve using the pinned CR-SQLite timestamp/version/site semantics; the conformance fixture locks a deterministic higher-cell-version conflict result across isolated actors. Corrosionex does not merge business meaning. Origin transactions propagate as complete versioned change sets, but concurrent transactions can produce a converged cell combination that neither origin committed serially.

## Availability and durability

Local commits remain available during isolation. Once healthy peers become reachable, QUIC broadcasts and anti-entropy converge complete change sets. Late and fresh nodes reconstruct user CRR state after applying the same schema. A preserved database keeps its actor identity; deleting/reseeding it produces a fresh actor. A write can be lost to survivors if its only origin disappears before dissemination. There is no convergence deadline, quorum receipt, causal read, consensus, or linearizability guarantee.

The conformance suite launches independent BEAM OS processes and controls them over stdin/stdout only. Database changes are never sent through the fixture control channel, Erlang distribution, shared database files, HTTP, or PostgreSQL.
