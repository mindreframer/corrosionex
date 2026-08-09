# EPIC005 Spec: Real Cluster Formation and Eventual Convergence

## Purpose

Prove that Corrosionex replicas running in independent BEAM OS processes form a cluster and converge through Corrosion's real SWIM membership, QUIC transport, broadcast, and anti-entropy mechanisms.

## Reference Inputs

- Roadmap: `@meta/@pm/ROADMAP001.md`
- EPIC003 supervised native runtime and lifecycle facts
- EPIC004 SQL, commit, transaction, and schema contracts
- Corrosion gossip, TLS, bootstrap, member, health, sync, compression, and conflict behavior
- Fly's owner-oriented service-discovery model described in the Corrosion documentation and engineering article

## Scope

In scope:

- complete validated peer bind/advertise/client addressing
- static and DNS bootstrap configuration
- member ID, cluster ID visibility, MTU/GSO, idle timeout, compression, TLS, and mTLS options
- redacted security configuration
- actor, member, membership-state, gap, queue/lag, fatal, and sync diagnostics
- independent-BEAM local fixtures using real kernel UDP/QUIC
- one-, two-, and three-node formation and bidirectional synchronization
- transaction propagation, conflict convergence, late join, restart, fresh identity, temporary isolation, healing, and catch-up
- owner-keyed schema and complete-state republication guidance

Out of scope:

- Erlang distribution as a replication transport
- automatic application membership authorization or placement
- consensus, quorum acknowledgements, leader election, leases, or linearizable reads
- dynamic destructive cluster reconfiguration beyond Corrosion's existing membership behavior
- production DNS/TLS infrastructure provisioning
- application-specific metadata schema

## Cluster Contract

A node with no reachable bootstrap peer remains a usable standalone local replica. A node with configured reachable peers announces itself, discovers membership through Corrosion, exchanges broadcasts, and periodically reconciles missing versions. Bootstrap is a discovery anchor, not a central source of truth.

Each node advertises a routable QUIC address. Plaintext is accepted only as an explicit trusted encrypted-overlay choice; otherwise TLS/mTLS inputs are validated and redacted. Elixir/Erlang RPC may start fixtures and request local SQL/status, but replicated changes travel only over Corrosion's UDP/QUIC endpoint.

Healthy connected replicas eventually converge. The API reports current local membership and synchronization evidence but does not promise a convergence deadline, remote acknowledgement, or a globally fresh read. Conflict tests lock the documented behavior to the pinned CR-SQLite version rather than inventing an application merge policy.

## Acceptance Criteria

- Peer configuration validates addresses, bootstrap, TLS combinations, compression, MTU, and limits with secret-safe inspection/errors.
- A standalone node accepts local reads and writes without peers.
- Independent BEAMs discover configured peers and report membership.
- Writes originating on every node become visible on every healthy reachable node.
- Multi-statement origin transactions propagate as complete versioned changes.
- Concurrent same-cell writes converge deterministically to the pinned CR-SQLite result.
- Late joiners and restarted existing replicas catch up.
- A node with a deleted local database receives a new actor identity and reconstructs current state from peers.
- Temporarily isolated nodes accept local writes and converge after connectivity returns.
- No test uses Erlang distribution, files, HTTP, or PostgreSQL to transfer replicated changes.

## Test Strategy

- Spawn disposable independent BEAM OS processes with unique directories and kernel UDP endpoints.
- Record runtime facts and socket endpoints from each node before writing.
- Poll explicit membership/version/query conditions with bounded deadlines and useful failure diagnostics.
- Use owner-keyed rows for normal tests and intentionally shared cells only for conflict tests.
- Stop/restart child BEAMs with and without preserving their database files.
- Introduce temporary unreachability through controlled transport hooks or isolated process/network fixtures, then heal explicitly.
- Capture and scan logs/errors/config for private keys, tokens, and SQL values.

## Quality Bar

- The conformance suite uses Corrosion's real transport and synchronization code.
- Tests are bounded, diagnosable, and do not pass from shared files or control-plane replication.
- Conflict expectations are exact for the pinned engine version.
- Documentation separates standalone availability, eventual convergence, and durability risk.
- Security defaults do not silently enable plaintext on an untrusted network.
- `bin/qa_check.sh` is green before the epic commit.
