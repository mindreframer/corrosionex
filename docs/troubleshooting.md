# Defaults, limits, and troubleshooting

## Frozen 0.1.0 defaults

`path` and `bind` are required. `advertise` and `client_bind` default to engine selection, `bootstrap` and `schema_paths` are empty, `cluster_id` is `0`, and `member_id` is generated. Plaintext is rejected by default: configure TLS or explicitly set `trusted_overlay: true`.

| Setting | Default |
|---|---:|
| page cache | 65,536 KiB |
| command queue | 64 |
| startup / command / shutdown | 15s / 5s / 10s |
| SQL bytes / parameters / transaction statements | 1,048,576 / 999 / 100 |
| eager result rows / bytes | 10,000 / 16,777,216 |
| stream batch rows | 256 |
| QUIC idle timeout | 30s |
| compression / level | false / 3 |
| GSO disabled | false |
| fatal policy | `:report` |

Per-call row, byte, batch, and timeout options may reduce but not exceed configured maxima. Endpoint ports and cluster/member IDs are 0–65,535; MTU is 1,200–65,535; compression level is 1–22; command queue is capped at 65,536.

Operations return `{:ok, value}`, `:ok`, or `{:error, %Corrosionex.Error{}}`. Stable categories are `:invalid_config`, `:invalid_sql`, `:native`, `:already_open`, `:not_ready`, `:closed`, `:busy`, `:timeout`, `:sqlite`, `:schema`, `:backup`, `:restore`, `:fatal`, `:unrecoverable`, and `:unsupported`. Only `:busy` and `:timeout` are marked retryable; retry with bounded backoff. A commit's version is local, not a peer receipt.

## Common failures

* **TLS required:** configure certificate/key/CA paths or set `trusted_overlay: true` only on an encrypted trusted network.
* **`:already_open`:** another resource in this BEAM owns the canonical database path or fixed bind endpoint. Close it and wait for counters to return to baseline; never bypass ownership with another SQLite library.
* **`:busy`:** the finite owner queue is full. Reduce concurrency or partition workloads among independently owned replicas; do not grow queues without measuring memory and latency.
* **`:timeout`:** work exceeded a caller/owner bound. Status may distinguish temporary load from fatal storage/task state. A timeout is not proof that a remote replica received a write.
* **result bound:** narrow the query or use `stream/4` with a deterministic `ORDER BY`. Stream batches are not one cross-batch snapshot.
* **schema rejection:** use non-null primary keys, defaults on non-null values, and additive changes only. Foreign keys and non-primary unique indexes are unsupported.
* **node does not join:** verify routable `advertise`, UDP reachability, matching `cluster_id`, bootstrap DNS, certificate trust, and MTU. `synchronize/2` requests rejoin but is not a convergence barrier.
* **native artifact unavailable:** install Rust 1.89.0 and force `CORROSIONEX_BUILD=1`, or deploy one of the three exact precompiled targets. Never copy an artifact from another libc/architecture.
* **`:fatal`:** stop sending work, capture redacted diagnostics, and follow application policy. Restore/reseed only while stopped.
* **`:unrecoverable`:** the native owner did not prove shutdown. Do not restart that path in the same BEAM; terminate the disposable OS process.

Keep database/WAL/SHM files writable only by the service account, preserve free disk space, and monitor queue, lag, gaps, critical-task, and fatal diagnostics. Native crashes can terminate the whole VM; supervision does not isolate a NIF.
