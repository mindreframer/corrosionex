//! Protocol-neutral embedded store operations.
//!
//! This module is the only client mutation seam. It preserves Corrosion's
//! timestamp, bookkeeper, local-change extraction, commit, and broadcast order.

use std::{
    ops::Deref,
    time::{Duration, Instant},
};

use compact_str::ToCompactString;
use corro_types::{
    agent::{Agent, ChangeError},
    api::{ColumnName, ExecResult, Statement},
    base::CrsqlDbVersion,
    broadcast::Timestamp,
    change::{insert_local_changes, InsertChangesInfo, SqliteValue},
};
use metrics::histogram;
use rusqlite::{params_from_iter, ToSql, Transaction};
use spawn::spawn_counted;
use sqlite_pool::{Committable, InterruptibleTransaction, SqliteConn};
use tokio::task::block_in_place;
use tracing::{error, trace};

use corro_types::broadcast::broadcast_changes;

#[derive(Debug)]
pub struct QueryResult {
    pub columns: Vec<ColumnName>,
    pub rows: Vec<Vec<SqliteValue>>,
    pub bytes: usize,
    pub elapsed: Duration,
}

#[derive(Debug)]
pub struct TransactionResult {
    pub results: Vec<ExecResult>,
    pub version: Option<CrsqlDbVersion>,
    pub elapsed: Duration,
}

pub async fn make_broadcastable_changes<F, T>(
    agent: &Agent,
    timeout: Option<u64>,
    f: F,
) -> Result<(T, Option<CrsqlDbVersion>, Duration), ChangeError>
where
    F: FnOnce(&InterruptibleTransaction<Transaction>) -> Result<T, ChangeError>,
{
    let actor_id = agent.actor_id();
    let mut conn = agent.pool().write_priority().await?;
    let start = Instant::now();
    let ts = Timestamp::from(agent.clock().new_timestamp());

    block_in_place(move || {
        let bookie_write = agent.bookie().write_lock_blocking();
        let mut book_writer = bookie_write.write_tx(agent.booked());
        let tx = conn
            .immediate_transaction()
            .map_err(|source| ChangeError::Rusqlite {
                source,
                actor_id: Some(actor_id),
                version: None,
            })?;
        let tx =
            InterruptibleTransaction::new(tx, timeout.map(Duration::from_secs), "embedded_store");

        tx.prepare_cached("SELECT crsql_set_ts(?)")
            .map_err(|source| ChangeError::Rusqlite {
                source,
                actor_id: Some(actor_id),
                version: None,
            })?
            .query_row([&ts], |row| row.get::<_, String>(0))
            .map_err(|source| ChangeError::Rusqlite {
                source,
                actor_id: Some(actor_id),
                version: None,
            })?;

        let ret = f(&tx)?;
        let insert_info = insert_local_changes(agent, &tx, &mut book_writer)?;
        tx.commit().map_err(|source| {
            let error = ChangeError::Rusqlite {
                source,
                actor_id: Some(actor_id),
                version: insert_info.as_ref().map(|info| info.db_version),
            };
            if let Some(issue) = error.fatal_db_issue() {
                error!("fatal DB issue detected: {issue}");
                agent.mark_unhealthy(issue);
            }
            error
        })?;

        let elapsed = start.elapsed();
        histogram!("corro.agent.changes.processing.time.seconds", "source" => "local")
            .record(elapsed);

        match insert_info {
            None => Ok((ret, None, elapsed)),
            Some(InsertChangesInfo {
                db_version,
                last_seq,
                ts,
            }) => {
                book_writer.commit();
                let agent = agent.clone();
                spawn_counted(
                    async move { broadcast_changes(agent, db_version, last_seq, ts).await },
                );
                Ok((ret, Some(db_version), elapsed))
            }
        }
    })
}

pub(crate) fn execute_statement<T>(
    tx: &InterruptibleTransaction<T>,
    stmt: &Statement,
) -> rusqlite::Result<usize>
where
    T: Deref<Target = rusqlite::Connection> + Committable,
{
    let mut prepared = tx.prepare(stmt.query())?;
    match stmt {
        Statement::Simple(_)
        | Statement::Verbose {
            params: None,
            named_params: None,
            ..
        } => prepared.execute([]),
        Statement::WithParams(_, params)
        | Statement::Verbose {
            params: Some(params),
            ..
        } => prepared.execute(params_from_iter(params)),
        Statement::WithNamedParams(_, params)
        | Statement::Verbose {
            named_params: Some(params),
            ..
        } => prepared.execute(
            params
                .iter()
                .map(|(key, value)| (key.as_str(), value as &dyn ToSql))
                .collect::<Vec<_>>()
                .as_slice(),
        ),
    }
}

pub async fn execute(
    agent: &Agent,
    statements: Vec<Statement>,
    timeout: Option<u64>,
) -> Result<TransactionResult, ChangeError> {
    let (results, version, elapsed) = make_broadcastable_changes(agent, timeout, move |tx| {
        statements
            .iter()
            .map(|statement| {
                let started = Instant::now();
                execute_statement(tx, statement)
                    .map(|rows_affected| ExecResult::Execute {
                        rows_affected,
                        time: started.elapsed().as_secs_f64(),
                    })
                    .map_err(|source| ChangeError::Rusqlite {
                        source,
                        actor_id: None,
                        version: None,
                    })
            })
            .collect::<Result<Vec<_>, _>>()
    })
    .await?;

    Ok(TransactionResult {
        results,
        version,
        elapsed,
    })
}

pub async fn query(
    agent: &Agent,
    statement: Statement,
    timeout: Option<Duration>,
    max_rows: usize,
    max_bytes: usize,
) -> Result<QueryResult, QueryError> {
    let conn = agent.pool().read().await?;
    block_in_place(move || {
        let conn = InterruptibleTransaction::new(conn.conn(), timeout, "embedded_query");
        let mut prepared = conn.prepare(statement.query())?;
        if !prepared.readonly() {
            return Err(QueryError::NotReadOnly);
        }
        let columns = prepared
            .columns()
            .iter()
            .map(|column| ColumnName(column.name().to_compact_string()))
            .collect();
        let started = Instant::now();
        let mut rows = match &statement {
            Statement::Simple(_)
            | Statement::Verbose {
                params: None,
                named_params: None,
                ..
            } => prepared.query([])?,
            Statement::WithParams(_, params)
            | Statement::Verbose {
                params: Some(params),
                ..
            } => prepared.query(params_from_iter(params))?,
            Statement::WithNamedParams(_, params)
            | Statement::Verbose {
                named_params: Some(params),
                ..
            } => prepared.query(
                params
                    .iter()
                    .map(|(key, value)| (key.as_str(), value as &dyn ToSql))
                    .collect::<Vec<_>>()
                    .as_slice(),
            )?,
        };
        let mut output = Vec::new();
        let mut bytes = 0usize;
        while let Some(row) = rows.next()? {
            if output.len() == max_rows {
                return Err(QueryError::RowLimit);
            }
            let values = (0..row.as_ref().column_count())
                .map(|index| row.get::<_, SqliteValue>(index))
                .collect::<rusqlite::Result<Vec<_>>>()?;
            bytes = bytes.saturating_add(values.iter().map(value_size).sum::<usize>());
            if bytes > max_bytes {
                return Err(QueryError::ByteLimit);
            }
            output.push(values);
        }
        trace!(rows = output.len(), bytes, "embedded read complete");
        Ok(QueryResult {
            columns,
            rows: output,
            bytes,
            elapsed: started.elapsed(),
        })
    })
}

fn value_size(value: &SqliteValue) -> usize {
    match value {
        SqliteValue::Null => 0,
        SqliteValue::Integer(_) | SqliteValue::Real(_) => 8,
        SqliteValue::Text(value) => value.len(),
        SqliteValue::Blob(value) => value.len(),
    }
}

#[derive(Debug, thiserror::Error)]
pub enum QueryError {
    #[error("could not acquire a read connection")]
    Pool(#[from] corro_types::sqlite::SqlitePoolError),
    #[error("sqlite query failed: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("statement is not read-only")]
    NotReadOnly,
    #[error("query row limit exceeded")]
    RowLimit,
    #[error("query byte limit exceeded")]
    ByteLimit,
}
