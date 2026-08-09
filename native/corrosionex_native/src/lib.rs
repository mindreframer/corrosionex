use std::panic::{catch_unwind, AssertUnwindSafe};

use std::time::Duration;

use rustler::{Atom, Env, LocalPid, ResourceArc, Term};

mod owner;
mod sql;

mod atoms {
    rustler::atoms! {
        ok,
        error,
        native,
        contained_panic
    }
}

#[rustler::nif]
fn smoke() -> (Atom, &'static str) {
    (atoms::ok(), env!("CARGO_PKG_VERSION"))
}

#[rustler::nif]
fn translated_error() -> (Atom, Atom, &'static str) {
    (
        atoms::error(),
        atoms::native(),
        "deterministic native error",
    )
}

#[rustler::nif]
fn contained_panic() -> (Atom, Atom, &'static str) {
    let result = catch_unwind(AssertUnwindSafe(|| {
        std::panic::resume_unwind(Box::new("contained test panic"));
    }));
    match result {
        Ok(()) => (atoms::ok(), atoms::native(), "unexpected success"),
        Err(_) => (
            atoms::error(),
            atoms::contained_panic(),
            "native panic contained",
        ),
    }
}

#[rustler::nif(schedule = "DirtyIo")]
fn node_open(
    env: Env<'_>,
    config: owner::NativeConfig,
) -> Result<(ResourceArc<owner::NodeResource>, owner::Ready), (String, String)> {
    owner::open(env, config)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_status(
    resource: ResourceArc<owner::NodeResource>,
    timeout_ms: u64,
) -> Result<owner::NativeStatus, (String, String)> {
    resource
        .status(Duration::from_millis(timeout_ms))
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_close(resource: ResourceArc<owner::NodeResource>) -> Result<(), (String, String)> {
    resource.close().map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_query(
    resource: ResourceArc<owner::NodeResource>,
    statement: sql::NativeStatement,
    timeout_ms: u64,
    max_rows: usize,
    max_bytes: usize,
) -> Result<sql::NativeQueryResult, (String, String)> {
    resource
        .query(
            statement,
            Duration::from_millis(timeout_ms),
            max_rows,
            max_bytes,
        )
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_execute(
    resource: ResourceArc<owner::NodeResource>,
    statements: Vec<sql::NativeStatement>,
    timeout_ms: u64,
) -> Result<sql::NativeCommit, (String, String)> {
    resource
        .execute(statements, Duration::from_millis(timeout_ms))
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_apply_schema(
    resource: ResourceArc<owner::NodeResource>,
    statements: Vec<String>,
) -> Result<(), (String, String)> {
    resource
        .apply_schema(statements)
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_backup(
    resource: ResourceArc<owner::NodeResource>,
    path: String,
    timeout_ms: u64,
) -> Result<owner::NativeBackup, (String, String)> {
    resource
        .backup(path, Duration::from_millis(timeout_ms))
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn restore_database(
    destination: String,
    backup: String,
) -> Result<owner::NativeRestore, (String, String)> {
    owner::restore_database(&destination, &backup).map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_synchronize(
    resource: ResourceArc<owner::NodeResource>,
    timeout_ms: u64,
) -> Result<(), (String, String)> {
    resource
        .synchronize(Duration::from_millis(timeout_ms))
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn node_stream_open(
    env: Env<'_>,
    resource: ResourceArc<owner::NodeResource>,
    owner_pid: LocalPid,
    statement: sql::NativeStatement,
    timeout_ms: u64,
    batch_rows: usize,
    max_bytes: usize,
) -> Result<ResourceArc<owner::CursorResource>, (String, String)> {
    resource
        .open_cursor(
            env,
            owner_pid,
            statement,
            Duration::from_millis(timeout_ms),
            batch_rows,
            max_bytes,
        )
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif(schedule = "DirtyIo")]
fn stream_fetch(
    cursor: ResourceArc<owner::CursorResource>,
    timeout_ms: u64,
) -> Result<sql::NativeBatch, (String, String)> {
    cursor
        .fetch(Duration::from_millis(timeout_ms))
        .map_err(owner::NativeError::tuple)
}

#[allow(clippy::needless_pass_by_value)]
#[rustler::nif]
fn stream_close(cursor: ResourceArc<owner::CursorResource>) {
    cursor.close_explicit();
}

#[rustler::nif]
fn native_counters() -> owner::Counters {
    owner::counters()
}

fn load(env: Env<'_>, _load_info: Term<'_>) -> bool {
    env.register::<owner::NodeResource>().is_ok() && env.register::<owner::CursorResource>().is_ok()
}

rustler::init!("Elixir.Corrosionex.Native", load = load);
