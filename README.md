# Corrosionex

Corrosionex embeds Corrosion's eventually consistent CR-SQLite replication engine in an Elixir application through Rustler. One BEAM OS process owns SQLite, SWIM membership, QUIC replication, broadcast dissemination, and anti-entropy—there is no Corrosion executable, Port, HTTP API, PostgreSQL listener, or admin socket.

> **0.1.0 is under roadmap implementation.** Supervised replicas and the bounded typed SQL/schema facade are available; multi-node conformance and release artifacts are still being completed.

## Consistency and ownership

A successful mutation is locally committed and immediately readable on that replica. It does not acknowledge receipt by another node. Reads may be stale, writes can be lost if an origin disappears before dissemination, and healthy reachable replicas converge according to the pinned CR-SQLite cell-conflict rules. Corrosionex is suitable for available metadata, not consensus, leases, financial ledgers, global uniqueness, or linearizable reads.

Database files are engine-owned. Never open a running Corrosionex database with Ecto, Exqlite, `sqlite3`, or another writable SQLite connection. Every write must use Corrosion's timestamp/bookkeeping/commit/broadcast path.

## Installation

```elixir
def deps do
  [{:corrosionex, "~> 0.1.0"}]
end
```

Supported release targets are GNU Linux x86-64, GNU Linux ARM64, and Apple Silicon macOS. See [replica lifecycle](docs/lifecycle.md), [typed SQL and schemas](docs/sql.md), [clustering and consistency](docs/clustering.md), [operations and recovery](docs/operations.md), [native safety](docs/native-safety.md), [provenance](docs/provenance.md), and [security](SECURITY.md).

## Development

The authoritative gate is:

```sh
bin/qa_check.sh
```

Rust 1.89.0 is pinned. Builds use only package-owned source and artifacts.

## Deferred in 0.1.0

Ecto, callback transactions, subscriptions, HTTP/PostgreSQL/admin APIs, a Port backend, destructive online migrations, quorum acknowledgement, and causal/linearizable reads are intentionally absent.
