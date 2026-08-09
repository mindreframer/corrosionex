# EPIC004 Plan: Typed SQL, Transactions, Streaming Reads, and Schema

## Progress

- [ ] Phase 4.1: Define null/integer/real/text/blob values, parameters, rows, results, commit descriptors, errors, and operation bounds.
- [ ] Phase 4.2: Implement read-only bounded eager queries through Corrosion's read pool with interruption and timeout behavior.
- [ ] Phase 4.3: Implement pull-based batched query streams with cursor ownership, early-halt cancellation, and bounded memory.
- [ ] Phase 4.4: Implement one-statement mutations through Corrosion's broadcastable write path and return local commit descriptors.
- [ ] Phase 4.5: Implement bounded ordered statement-list transactions with complete rollback and one origin version.
- [ ] Phase 4.6: Expose additive file/SQL schema application and deterministic Corrosion constraint errors.
- [ ] Phase 4.7: Pass the epic gate, verify every SQL/write/schema invariant, and prepare the focused commit.

## Implementation Steps

1. Define Elixir structs/types and Rust codecs for SQLite values, positional/named params, query batches, affected rows, actor/version descriptors, limits, and stable errors.
2. Add read-only prepared query execution with validated SQL/parameter/result/time bounds, eager result caps, and SQLite interruption on timeout/cancellation.
3. Add a native cursor resource and Elixir pull stream whose demand fetches one bounded batch and whose halt/owner-down/close paths release the checked-out read connection.
4. Route execute calls to EPIC002's store service and preserve timestamp, bookkeeper lock, CR-SQLite local-change discovery, commit, and broadcast scheduling.
5. Validate and execute statement lists in one transaction, return per-statement affected rows plus one commit descriptor, and prove every failure path rolls back without broadcast.
6. Expose schema paths and explicit schema SQL through Corrosion's parser/application code, including additive reload and every documented restriction.
7. Run and fix `bin/qa_check.sh`, inspect bounded-memory/resource and broadcast assertions, confirm deferred APIs remain absent, and only then prepare the epic commit.

## Test Isolation Checklist

- [ ] Every SQL test owns one isolated schema and database path.
- [ ] Value fixtures distinguish UTF-8 text from explicit arbitrary blobs.
- [ ] Large-query fixtures exceed configured eager/batch limits without excessive test memory.
- [ ] Cursor lifecycle tests use demand barriers and owner monitors rather than sleeps.
- [ ] Broadcast assertions use isolated receivers/bookkeepers and account for no-op transactions.
- [ ] Timeout/close tests confirm SQLite, cursor, pool, and command ownership cleanup.
- [ ] Schema tests do not mutate shared schema directories or depend on file order.

## Quality Gate

- [ ] Value/parameter/result/error and all configured-bound tests pass.
- [ ] Read-only enforcement, eager query, streaming query, interruption, and cleanup tests pass.
- [ ] Execute and transaction tests prove local visibility, rollback, version, and broadcast semantics.
- [ ] Additive schema and every documented rejection case pass.
- [ ] No raw writable handle, Ecto, callback transaction, subscription, or remote-ack API is present.
- [ ] `bin/qa_check.sh` is green and the diff is limited to Epic 4 scope.
- [ ] Commit title and informative body follow the commit rule.

## Commit Rule

Run:

```sh
bin/qa_check.sh
```

Only if it passes and all Epic 4 criteria are complete, create one focused commit using `roadmap001 - epic 4 - expose safe embedded SQL`. The body must summarize typed values, bounded queries/streams, broadcastable writes, transaction rollback/version behavior, schema constraints, and QA verification. Do not commit unbounded or write-bypassing paths.
