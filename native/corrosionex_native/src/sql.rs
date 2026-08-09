use std::{collections::HashMap, time::Duration};

use corro_agent::store::{QueryResult, TransactionResult};
use corro_types::{
    api::{ExecResult, SqliteParam, Statement},
    change::SqliteValue,
};
use rustler::{NifMap, NifTaggedEnum};

use crate::owner::NativeError;

#[derive(Clone, Debug, NifTaggedEnum)]
pub enum NativeValue {
    Null,
    Integer(i64),
    Real(f64),
    Text(String),
    Blob(Vec<u8>),
}

impl NativeValue {
    fn into_param(self) -> SqliteParam {
        match self {
            Self::Null => SqliteParam::Null,
            Self::Integer(value) => SqliteParam::Integer(value),
            Self::Real(value) => SqliteParam::Real(value),
            Self::Text(value) => SqliteParam::Text(value.into()),
            Self::Blob(value) => SqliteParam::Blob(value.into()),
        }
    }
}

impl From<SqliteValue> for NativeValue {
    fn from(value: SqliteValue) -> Self {
        match value {
            SqliteValue::Null => Self::Null,
            SqliteValue::Integer(value) => Self::Integer(value),
            SqliteValue::Real(value) => Self::Real(value.0),
            SqliteValue::Text(value) => Self::Text(value.into()),
            SqliteValue::Blob(value) => Self::Blob(value.into_vec()),
        }
    }
}

#[derive(Clone, Debug, NifTaggedEnum)]
pub enum NativeParams {
    Positional(Vec<NativeValue>),
    Named(Vec<(String, NativeValue)>),
}

#[derive(Clone, Debug, NifMap)]
pub struct NativeStatement {
    pub sql: String,
    pub params: NativeParams,
}

impl NativeStatement {
    pub fn into_statement(self) -> Statement {
        match self.params {
            NativeParams::Positional(values) if values.is_empty() => Statement::Simple(self.sql),
            NativeParams::Positional(values) => Statement::WithParams(
                self.sql,
                values.into_iter().map(NativeValue::into_param).collect(),
            ),
            NativeParams::Named(values) => Statement::WithNamedParams(
                self.sql,
                values
                    .into_iter()
                    .map(|(key, value)| (key, value.into_param()))
                    .collect::<HashMap<_, _>>(),
            ),
        }
    }
}

#[derive(Clone, Debug, NifMap)]
pub struct NativeQueryResult {
    pub columns: Vec<String>,
    pub rows: Vec<Vec<NativeValue>>,
    pub bytes: usize,
    pub elapsed_us: u64,
}

impl From<QueryResult> for NativeQueryResult {
    fn from(result: QueryResult) -> Self {
        Self {
            columns: result
                .columns
                .into_iter()
                .map(|column| column.0.into())
                .collect(),
            rows: result
                .rows
                .into_iter()
                .map(|row| row.into_iter().map(NativeValue::from).collect())
                .collect(),
            bytes: result.bytes,
            elapsed_us: duration_us(result.elapsed),
        }
    }
}

#[derive(Clone, Debug, NifMap)]
pub struct NativeCommit {
    pub actor_id: String,
    pub version: Option<u64>,
    pub affected_rows: Vec<usize>,
    pub elapsed_us: u64,
}

pub fn commit(actor_id: String, result: TransactionResult) -> Result<NativeCommit, NativeError> {
    let affected_rows = result
        .results
        .into_iter()
        .map(|result| match result {
            ExecResult::Execute { rows_affected, .. } => Ok(rows_affected),
            ExecResult::Error { .. } => Err(NativeError::new(
                "sqlite",
                "Corrosion store returned a statement error",
            )),
        })
        .collect::<Result<Vec<_>, _>>()?;
    Ok(NativeCommit {
        actor_id,
        version: result.version.map(|version| version.0),
        affected_rows,
        elapsed_us: duration_us(result.elapsed),
    })
}

#[derive(Clone, Debug, NifMap)]
pub struct NativeBatch {
    pub columns: Vec<String>,
    pub rows: Vec<Vec<NativeValue>>,
    pub done: bool,
    pub bytes: usize,
}

#[derive(Clone, Debug)]
pub struct CursorState {
    pub statement: NativeStatement,
    pub offset: usize,
    pub batch_rows: usize,
    pub max_bytes: usize,
    pub timeout: Duration,
}

impl NativeBatch {
    pub fn from_query(result: QueryResult, batch_rows: usize) -> Self {
        let done = result.rows.len() < batch_rows;
        let query = NativeQueryResult::from(result);
        Self {
            columns: query.columns,
            rows: query.rows,
            done,
            bytes: query.bytes,
        }
    }
}

fn duration_us(duration: Duration) -> u64 {
    u64::try_from(duration.as_micros()).unwrap_or(u64::MAX)
}
