# Operations, recovery, and capacity

## Diagnostics and telemetry

`Corrosionex.Node.status/2` is a bounded pull snapshot: lifecycle/fatal state, actor and cluster IDs, actual peer endpoint, known members, bookkeeping gaps, queue size, p99 apply lag, critical-task state, and fixed resource capacities. SQL, parameters, rows, paths, and transport secrets are absent.

Applications attach their own `:telemetry` handlers. Command spans emit:

- `[:corrosionex, :command, :start]` with `system_time`
- `[:corrosionex, :command, :stop]` with native-unit `duration`
- `[:corrosionex, :command, :exception]` with a bounded reason category
- `[:corrosionex, :node, :start | :stop]` with actor and lifecycle state

Metadata cardinality is limited to operation/result atoms and actor IDs. No SQL text/value, row, TLS path/key, bootstrap credential, or database path is emitted.

Native calls have bounded queues and deadlines. `:busy` means queue saturation; `:timeout` means the owner did not complete within the call bound; `:sqlite` interruption is distinct from a fatal storage category. Fatal database errors and critical task exit become health state. If shutdown itself exceeds its deadline, path/address ownership stays unsafe and the call returns `:unrecoverable`. `fatal_policy: {Module, :callback, args}` is an application hook; Corrosionex never stops the BEAM itself.

## Backup, restore, and reseed

```elixir
{:ok, snapshot} = Corrosionex.backup(node, "/backups/metadata.db")
:ok = Corrosionex.Node.close(node)
{:ok, restore} = Corrosionex.restore(config, "/backups/metadata.db")
```

Backup uses SQLite `VACUUM INTO` against Corrosion-owned state, verifies `quick_check`, rewrites the source site ordinal into historical actor state, clears per-node membership/subscription state, checkpoints, and atomically renames a complete staging file. A backup reports its source actor and `restore_identity: "fresh"`.

Restore is stopped-only and refuses a destination reserved by a running node. It verifies the input, copies and fsyncs staging, removes stopped stale WAL/SHM files, and atomically publishes the destination. Starting it creates a fresh actor while preserving historical change attribution and the configured cluster ID. Storage scheduling, retention, encryption, and whole-cluster orchestration remain application responsibilities. Online destructive schema migration is not implied.

## Certified embedded envelope

The conservative 0.1.0 envelope is **three active replicas per BEAM**, each with:

- one native owner thread and two Tokio workers;
- a 64 MiB default write page cache (`cache_size_kib: 65_536`);
- one lazy write connection, a lazy bounded read pool, and finite command/write/gossip queues;
- one peer listener and Corrosion's bounded outgoing QUIC endpoint set.

Automated stepped tests start, write, and close three siblings, then soak seven repeated start/work/stop cycles and require owner/runtime/resource/cursor/socket reservations to return to zero. Larger counts require application-specific measurement; this is not a hostile multi-tenant boundary.

## Native coexistence

The release audit checks actual dynamic exports and linked libraries. On Apple Silicon, the NIF exports `_nif_init` plus Ring's required `_GFp_armcap_P` capability datum; Linux hides static-library exports. Corrosionex and Exqlite are loaded and exercised in one BEAM against disjoint files. This proves symbol/load coexistence, not shared-file compatibility: each SQLite engine must own separate database files.
