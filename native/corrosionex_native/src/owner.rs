use std::{
    collections::{HashMap, HashSet},
    fs,
    net::SocketAddr,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
        mpsc::{self, Receiver, SyncSender},
        Arc, Mutex, OnceLock,
    },
    thread::{self, JoinHandle},
    time::Duration,
};

use corro_agent::embedded::EmbeddedHandle;
use corro_types::{
    actor::{ClusterId, MemberId},
    broadcast::{FocaCmd, FocaInput},
    config::{Config, TlsClientConfig, TlsConfig},
};
use rusqlite::{OpenFlags, OptionalExtension};
use rustler::{Env, LocalPid, Monitor, NifMap, Resource, ResourceArc};

use crate::sql::{CursorState, NativeBatch, NativeCommit, NativeQueryResult, NativeStatement};

static RESERVATIONS: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();
static RESOURCES: AtomicUsize = AtomicUsize::new(0);
static OWNERS: AtomicUsize = AtomicUsize::new(0);
static RUNNING: AtomicUsize = AtomicUsize::new(0);
static CLOSING: AtomicUsize = AtomicUsize::new(0);
static FAILED: AtomicUsize = AtomicUsize::new(0);
static CURSORS: AtomicUsize = AtomicUsize::new(0);
static NEXT_CURSOR_ID: AtomicU64 = AtomicU64::new(1);

#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, NifMap)]
pub struct NativeConfig {
    pub path: String,
    pub bind: String,
    pub advertise: Option<String>,
    pub client_bind: Option<String>,
    pub bootstrap: Vec<String>,
    pub schema_paths: Vec<String>,
    pub cache_size_kib: i64,
    pub command_queue: usize,
    pub startup_timeout_ms: u64,
    pub shutdown_timeout_ms: u64,
    pub trusted_overlay: bool,
    pub member_id: Option<u16>,
    pub cluster_id: u16,
    pub max_mtu: Option<u16>,
    pub idle_timeout_secs: u32,
    pub disable_gso: bool,
    pub compression: bool,
    pub compression_level: i32,
    pub tls_cert_file: Option<String>,
    pub tls_key_file: Option<String>,
    pub tls_ca_file: Option<String>,
    pub tls_insecure: bool,
    pub tls_client_cert_file: Option<String>,
    pub tls_client_key_file: Option<String>,
}

#[derive(Clone, Debug, NifMap)]
pub struct Ready {
    pub actor_id: String,
    pub peer_address: String,
    pub owner_threads: usize,
    pub tokio_worker_threads: usize,
}

#[derive(Clone, Debug, NifMap)]
pub struct NativeMember {
    pub actor_id: String,
    pub address: String,
    pub state: String,
    pub ring: Option<u8>,
    pub last_sync: Option<String>,
}

#[derive(Clone, Debug, NifMap)]
pub struct NativeBackup {
    pub path: String,
    pub bytes: u64,
    pub source_actor_id: String,
    pub restore_identity: String,
}

#[derive(Clone, Debug, NifMap)]
pub struct NativeStatus {
    pub state: String,
    pub actor_id: Option<String>,
    pub peer_address: Option<String>,
    pub fatal: Option<String>,
    pub cluster_id: u16,
    pub members: Vec<NativeMember>,
    pub gaps: i64,
    pub queue_size: u64,
    pub p99_lag: Option<f64>,
    pub critical_task_exited: bool,
    pub queue_capacity: usize,
}

#[derive(Clone, Debug)]
struct SharedState {
    lifecycle: String,
    actor_id: Option<String>,
    peer_address: Option<String>,
    fatal: Option<String>,
}

pub struct NodeResource {
    command_tx: SyncSender<Command>,
    state: Arc<Mutex<SharedState>>,
    join: Mutex<Option<JoinHandle<()>>>,
    shutdown_timeout: Duration,
}

impl Resource for NodeResource {
    const IMPLEMENTS_DOWN: bool = true;

    fn down<'a>(&'a self, _env: Env<'a>, _pid: LocalPid, _monitor: Monitor) {
        self.request_shutdown();
    }
}

impl Drop for NodeResource {
    fn drop(&mut self) {
        self.request_shutdown();
        let _ = self.join.lock().map(|mut join| join.take());
        RESOURCES.fetch_sub(1, Ordering::SeqCst);
    }
}

pub struct CursorResource {
    command_tx: SyncSender<Command>,
    id: u64,
    closed: AtomicBool,
}

impl Resource for CursorResource {
    const IMPLEMENTS_DOWN: bool = true;

    fn down<'a>(&'a self, _env: Env<'a>, _pid: LocalPid, _monitor: Monitor) {
        self.close();
    }
}

impl Drop for CursorResource {
    fn drop(&mut self) {
        self.close();
    }
}

impl CursorResource {
    fn close(&self) {
        if !self.closed.swap(true, Ordering::SeqCst) {
            let _ = self.command_tx.try_send(Command::CursorClose(self.id));
            CURSORS.fetch_sub(1, Ordering::SeqCst);
        }
    }

    pub fn fetch(&self, timeout: Duration) -> Result<NativeBatch, NativeError> {
        if self.closed.load(Ordering::SeqCst) {
            return Err(NativeError::new("closed", "query cursor is closed"));
        }
        let (reply, receiver) = mpsc::sync_channel(1);
        self.command_tx
            .try_send(Command::CursorFetch { id: self.id, reply })
            .map_err(command_send_error)?;
        receive_result(receiver, timeout, "stream fetch")
    }

    pub fn close_explicit(&self) {
        self.close();
    }
}

impl NodeResource {
    fn request_shutdown(&self) {
        let _ = self.command_tx.try_send(Command::Shutdown(None));
        if let Ok(mut state) = self.state.lock() {
            if state.lifecycle == "ready" {
                state.lifecycle = "closing".into();
            }
        }
    }

    pub fn status(&self, timeout: Duration) -> Result<NativeStatus, NativeError> {
        let (tx, rx) = mpsc::sync_channel(1);
        self.command_tx
            .try_send(Command::Status(tx))
            .map_err(|error| match error {
                mpsc::TrySendError::Full(_) => {
                    NativeError::new("busy", "native command queue is full")
                }
                mpsc::TrySendError::Disconnected(_) => {
                    NativeError::new("closed", "native owner is closed")
                }
            })?;
        rx.recv_timeout(timeout)
            .map_err(|_| NativeError::new("timeout", "native status command timed out"))
    }

    pub fn query(
        &self,
        statement: NativeStatement,
        timeout: Duration,
        max_rows: usize,
        max_bytes: usize,
    ) -> Result<NativeQueryResult, NativeError> {
        let (reply, receiver) = mpsc::sync_channel(1);
        self.submit(Command::Query {
            statement,
            timeout,
            max_rows,
            max_bytes,
            reply,
        })?;
        receive_result(receiver, timeout, "query")
    }

    pub fn execute(
        &self,
        statements: Vec<NativeStatement>,
        timeout: Duration,
    ) -> Result<NativeCommit, NativeError> {
        let (reply, receiver) = mpsc::sync_channel(1);
        self.submit(Command::Execute {
            statements,
            timeout,
            reply,
        })?;
        receive_result(receiver, timeout, "execute")
    }

    pub fn backup(&self, path: String, timeout: Duration) -> Result<NativeBackup, NativeError> {
        let (reply, receiver) = mpsc::sync_channel(1);
        self.submit(Command::Backup { path, reply })?;
        receive_result(receiver, timeout, "backup")
    }

    pub fn synchronize(&self, timeout: Duration) -> Result<(), NativeError> {
        let (reply, receiver) = mpsc::sync_channel(1);
        self.submit(Command::Synchronize { reply })?;
        receive_result(receiver, timeout, "synchronize")
    }

    pub fn apply_schema(&self, statements: Vec<String>) -> Result<(), NativeError> {
        let (reply, receiver) = mpsc::sync_channel(1);
        self.submit(Command::Schema { statements, reply })?;
        receive_result(receiver, self.shutdown_timeout, "schema")
    }

    pub fn open_cursor(
        &self,
        env: Env<'_>,
        owner_pid: LocalPid,
        statement: NativeStatement,
        timeout: Duration,
        batch_rows: usize,
        max_bytes: usize,
    ) -> Result<ResourceArc<CursorResource>, NativeError> {
        let id = NEXT_CURSOR_ID.fetch_add(1, Ordering::SeqCst);
        let (reply, receiver) = mpsc::sync_channel(1);
        self.submit(Command::CursorOpen {
            id,
            state: CursorState {
                statement,
                offset: 0,
                batch_rows,
                max_bytes,
                timeout,
            },
            reply,
        })?;
        receive_result(receiver, timeout, "stream open")?;
        let resource = ResourceArc::new(CursorResource {
            command_tx: self.command_tx.clone(),
            id,
            closed: AtomicBool::new(false),
        });
        CURSORS.fetch_add(1, Ordering::SeqCst);
        env.monitor(&resource, &owner_pid)
            .ok_or_else(|| NativeError::new("native", "could not monitor stream owner"))?;
        Ok(resource)
    }

    fn submit(&self, command: Command) -> Result<(), NativeError> {
        self.command_tx
            .try_send(command)
            .map_err(|error| match error {
                mpsc::TrySendError::Full(_) => {
                    NativeError::new("busy", "native command queue is full")
                }
                mpsc::TrySendError::Disconnected(_) => {
                    NativeError::new("closed", "native owner is closed")
                }
            })
    }

    pub fn close(&self) -> Result<(), NativeError> {
        let lifecycle = self
            .state
            .lock()
            .map_err(|_| NativeError::new("fatal", "native lifecycle lock poisoned"))?
            .lifecycle
            .clone();
        if lifecycle == "closed" {
            return Ok(());
        }
        if lifecycle == "unrecoverable" {
            return Err(NativeError::new(
                "unrecoverable",
                "native owner previously exceeded its shutdown bound",
            ));
        }

        let (tx, rx) = mpsc::sync_channel(1);
        match self.command_tx.try_send(Command::Shutdown(Some(tx))) {
            Ok(()) => {}
            Err(mpsc::TrySendError::Full(_)) => {
                return Err(NativeError::new("busy", "native command queue is full"));
            }
            Err(mpsc::TrySendError::Disconnected(_)) => return Ok(()),
        }

        let Ok(result) = rx.recv_timeout(self.shutdown_timeout) else {
            if let Ok(mut state) = self.state.lock() {
                state.lifecycle = "unrecoverable".into();
                state.fatal = Some("native shutdown deadline exceeded".into());
            }
            return Err(NativeError::new(
                "unrecoverable",
                "native shutdown deadline exceeded",
            ));
        };
        result?;

        let join = self
            .join
            .lock()
            .map_err(|_| NativeError::new("fatal", "native join lock poisoned"))?
            .take();
        if let Some(join) = join {
            join.join()
                .map_err(|_| NativeError::new("fatal", "native owner thread panicked"))?;
        }
        Ok(())
    }
}

#[allow(clippy::needless_pass_by_value)]
fn command_send_error(error: mpsc::TrySendError<Command>) -> NativeError {
    match error {
        mpsc::TrySendError::Full(_) => NativeError::new("busy", "native command queue is full"),
        mpsc::TrySendError::Disconnected(_) => NativeError::new("closed", "native owner is closed"),
    }
}

#[allow(clippy::needless_pass_by_value)]
fn receive_result<T>(
    receiver: Receiver<Result<T, NativeError>>,
    timeout: Duration,
    operation: &'static str,
) -> Result<T, NativeError> {
    receiver
        .recv_timeout(timeout + Duration::from_millis(100))
        .map_err(|_| NativeError::new("timeout", format!("native {operation} command timed out")))?
}

#[derive(Debug, Clone)]
pub struct NativeError {
    pub category: &'static str,
    pub message: String,
}

impl NativeError {
    pub(crate) fn new(category: &'static str, message: impl Into<String>) -> Self {
        Self {
            category,
            message: message.into(),
        }
    }

    pub fn tuple(self) -> (String, String) {
        (self.category.into(), self.message)
    }
}

enum Command {
    Status(SyncSender<NativeStatus>),
    Query {
        statement: NativeStatement,
        timeout: Duration,
        max_rows: usize,
        max_bytes: usize,
        reply: SyncSender<Result<NativeQueryResult, NativeError>>,
    },
    Execute {
        statements: Vec<NativeStatement>,
        timeout: Duration,
        reply: SyncSender<Result<NativeCommit, NativeError>>,
    },
    Schema {
        statements: Vec<String>,
        reply: SyncSender<Result<(), NativeError>>,
    },
    Synchronize {
        reply: SyncSender<Result<(), NativeError>>,
    },
    Backup {
        path: String,
        reply: SyncSender<Result<NativeBackup, NativeError>>,
    },
    CursorOpen {
        id: u64,
        state: CursorState,
        reply: SyncSender<Result<(), NativeError>>,
    },
    CursorFetch {
        id: u64,
        reply: SyncSender<Result<NativeBatch, NativeError>>,
    },
    CursorClose(u64),
    Shutdown(Option<SyncSender<Result<(), NativeError>>>),
}

struct ReservationGuard {
    keys: Vec<String>,
}

impl Drop for ReservationGuard {
    fn drop(&mut self) {
        if let Ok(mut reservations) = reservations().lock() {
            for key in &self.keys {
                reservations.remove(key);
            }
        }
    }
}

pub fn open(
    env: Env<'_>,
    config: NativeConfig,
) -> Result<(ResourceArc<NodeResource>, Ready), (String, String)> {
    open_inner(env, config).map_err(NativeError::tuple)
}

fn open_inner(
    env: Env<'_>,
    config: NativeConfig,
) -> Result<(ResourceArc<NodeResource>, Ready), NativeError> {
    validate_config(&config)?;
    let db_path = canonical_database_path(&config.path)?;
    let bind: SocketAddr = config
        .bind
        .parse()
        .map_err(|_| NativeError::new("invalid_config", "invalid peer bind address"))?;
    let mut keys = vec![format!("path:{}", db_path.display())];
    if bind.port() != 0 {
        keys.push(format!("bind:{bind}"));
    }
    reserve(&keys)?;
    let guard = ReservationGuard { keys };

    let queue_capacity = config.command_queue;
    let shutdown_timeout = Duration::from_millis(config.shutdown_timeout_ms);
    let startup_timeout = Duration::from_millis(config.startup_timeout_ms);
    let (command_tx, command_rx) = mpsc::sync_channel(queue_capacity);
    let (ready_tx, ready_rx) = mpsc::sync_channel(1);
    let state = Arc::new(Mutex::new(SharedState {
        lifecycle: "starting".into(),
        actor_id: None,
        peer_address: None,
        fatal: None,
    }));
    let thread_state = Arc::clone(&state);
    let thread_name = format!(
        "corrosionex-{}",
        db_path.file_name().unwrap_or_default().to_string_lossy()
    );
    let join = thread::Builder::new()
        .name(thread_name)
        .spawn(move || owner_main(config, db_path, command_rx, ready_tx, thread_state, guard))
        .map_err(|error| {
            NativeError::new("native", format!("could not start native owner: {error}"))
        })?;

    let ready = match ready_rx.recv_timeout(startup_timeout) {
        Ok(Ok(ready)) => ready,
        Ok(Err(error)) => {
            let _ = join.join();
            return Err(error);
        }
        Err(_) => {
            drop(command_tx);
            return Err(NativeError::new(
                "timeout",
                "native startup deadline exceeded",
            ));
        }
    };

    let resource = ResourceArc::new(NodeResource {
        command_tx,
        state,
        join: Mutex::new(Some(join)),
        shutdown_timeout,
    });
    RESOURCES.fetch_add(1, Ordering::SeqCst);
    env.monitor(&resource, &env.pid())
        .ok_or_else(|| NativeError::new("native", "could not monitor Elixir owner"))?;
    Ok((resource, ready))
}

#[allow(
    clippy::too_many_lines,
    clippy::needless_pass_by_value,
    clippy::option_if_let_else
)]
fn owner_main(
    config: NativeConfig,
    db_path: PathBuf,
    command_rx: Receiver<Command>,
    ready_tx: SyncSender<Result<Ready, NativeError>>,
    state: Arc<Mutex<SharedState>>,
    _reservation: ReservationGuard,
) {
    OWNERS.fetch_add(1, Ordering::SeqCst);
    let runtime = match tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
    {
        Ok(runtime) => runtime,
        Err(error) => {
            FAILED.fetch_add(1, Ordering::SeqCst);
            let _ = ready_tx.send(Err(NativeError::new(
                "native",
                format!("could not build Tokio runtime: {error}"),
            )));
            OWNERS.fetch_sub(1, Ordering::SeqCst);
            return;
        }
    };

    let corrosion_config = match corrosion_config(&config, &db_path) {
        Ok(config) => config,
        Err(error) => {
            FAILED.fetch_add(1, Ordering::SeqCst);
            let _ = ready_tx.send(Err(error));
            OWNERS.fetch_sub(1, Ordering::SeqCst);
            return;
        }
    };
    let handle = match runtime.block_on(EmbeddedHandle::start(corrosion_config)) {
        Ok(handle) => handle,
        Err(error) => {
            FAILED.fetch_add(1, Ordering::SeqCst);
            let _ = ready_tx.send(Err(NativeError::new(
                "native",
                format!("embedded Corrosion startup failed: {error}"),
            )));
            OWNERS.fetch_sub(1, Ordering::SeqCst);
            return;
        }
    };

    if handle.agent().cluster_id().0 != config.cluster_id {
        let persisted = runtime.block_on(async {
            let connection = handle
                .agent()
                .pool()
                .write_priority()
                .await
                .map_err(|error| error.to_string())?;
            connection
                .execute(
                    "INSERT OR REPLACE INTO __corro_state (key, value) VALUES ('cluster_id', ?)",
                    [config.cluster_id],
                )
                .map_err(|error| error.to_string())?;
            drop(connection);
            Ok::<_, String>(())
        });
        if let Err(error) = persisted {
            let _ = ready_tx.send(Err(NativeError::new(
                "native",
                format!("could not persist cluster identity: {error}"),
            )));
            let _ = runtime
                .block_on(handle.shutdown(Duration::from_millis(config.shutdown_timeout_ms)));
            OWNERS.fetch_sub(1, Ordering::SeqCst);
            return;
        }
        handle.agent().set_cluster_id(ClusterId(config.cluster_id));
    }

    let ready = Ready {
        actor_id: handle.agent().actor_id().to_string(),
        peer_address: handle
            .peer_addr()
            .map_or_else(|_| config.bind.clone(), |address| address.to_string()),
        owner_threads: 1,
        tokio_worker_threads: 2,
    };
    if let Ok(mut shared) = state.lock() {
        shared.lifecycle = "ready".into();
        shared.actor_id = Some(ready.actor_id.clone());
        shared.peer_address = Some(ready.peer_address.clone());
    }
    RUNNING.fetch_add(1, Ordering::SeqCst);
    if ready_tx.send(Ok(ready)).is_err() {
        let _ =
            runtime.block_on(handle.shutdown(Duration::from_millis(config.shutdown_timeout_ms)));
        RUNNING.fetch_sub(1, Ordering::SeqCst);
        OWNERS.fetch_sub(1, Ordering::SeqCst);
        return;
    }

    let mut shutdown_reply = None;
    let mut cursors: HashMap<u64, CursorState> = HashMap::new();
    loop {
        match command_rx.recv() {
            Ok(Command::Status(reply)) => {
                let fatal = handle.fatal_issue().map(str::to_owned).or_else(|| {
                    handle
                        .critical_task_exited()
                        .then(|| "critical native task exited".to_owned())
                });
                if fatal.is_some() {
                    if let Ok(mut shared) = state.lock() {
                        shared.lifecycle = "fatal".into();
                        shared.fatal.clone_from(&fatal);
                    }
                }
                let members = {
                    let members = handle.agent().members().read();
                    members
                        .states
                        .iter()
                        .map(|(actor_id, member)| NativeMember {
                            actor_id: actor_id.to_string(),
                            address: member.addr.to_string(),
                            state: "known".into(),
                            ring: member.ring,
                            last_sync: member.last_sync_ts.map(|timestamp| timestamp.to_string()),
                        })
                        .collect()
                };
                let gaps = runtime.block_on(async {
                    let connection = handle.agent().pool().read().await.ok()?;
                    connection
                        .query_row(
                            "SELECT COALESCE(SUM(end - start + 1), 0) FROM __corro_bookkeeping_gaps",
                            [],
                            |row| row.get::<_, i64>(0),
                        )
                        .ok()
                });
                let tracker = handle.agent().metrics_tracker();
                let snapshot = state.lock().ok().map(|shared| NativeStatus {
                    state: shared.lifecycle.clone(),
                    actor_id: shared.actor_id.clone(),
                    peer_address: shared.peer_address.clone(),
                    fatal: shared.fatal.clone(),
                    cluster_id: handle.agent().cluster_id().0,
                    members,
                    gaps: gaps.unwrap_or_default(),
                    queue_size: tracker.queue_size(),
                    p99_lag: tracker.quantile_lag(0.99),
                    critical_task_exited: handle.critical_task_exited(),
                    queue_capacity: config.command_queue,
                });
                if let Some(snapshot) = snapshot {
                    let _ = reply.send(snapshot);
                }
            }
            Ok(Command::Query {
                statement,
                timeout,
                max_rows,
                max_bytes,
                reply,
            }) => {
                let result = runtime
                    .block_on(corro_agent::store::query(
                        handle.agent(),
                        statement.into_statement(),
                        Some(timeout),
                        max_rows,
                        max_bytes,
                    ))
                    .map(NativeQueryResult::from)
                    .map_err(|error| NativeError::new("sqlite", error.to_string()));
                let _ = reply.send(result);
            }
            Ok(Command::Execute {
                statements,
                timeout,
                reply,
            }) => {
                let statements = statements
                    .into_iter()
                    .map(NativeStatement::into_statement)
                    .collect();
                let seconds = timeout.as_secs().max(1);
                let result = runtime
                    .block_on(corro_agent::store::execute(
                        handle.agent(),
                        statements,
                        Some(seconds),
                    ))
                    .map_err(|error| NativeError::new("sqlite", error.to_string()))
                    .and_then(|result| {
                        crate::sql::commit(handle.agent().actor_id().to_string(), result)
                    });
                let _ = reply.send(result);
            }
            Ok(Command::Schema { statements, reply }) => {
                let result = runtime
                    .block_on(corro_agent::agent::util::execute_schema(
                        handle.agent(),
                        statements,
                    ))
                    .map_err(|error| NativeError::new("schema", error.to_string()));
                let _ = reply.send(result);
            }
            Ok(Command::Backup { path, reply }) => {
                let result = create_backup(handle.agent(), &path);
                let _ = reply.send(result);
            }
            Ok(Command::Synchronize { reply }) => {
                let result = runtime.block_on(async {
                    let (rejoin_tx, rejoin_rx) = tokio::sync::oneshot::channel();
                    handle
                        .agent()
                        .tx_foca()
                        .send(FocaInput::Cmd(FocaCmd::Rejoin(rejoin_tx)))
                        .await
                        .map_err(|_| NativeError::new("closed", "membership runtime is closed"))?;
                    rejoin_rx
                        .await
                        .map_err(|_| NativeError::new("closed", "membership response was closed"))?
                        .map_err(|error| NativeError::new("native", error.to_string()))
                });
                let _ = reply.send(result);
            }
            Ok(Command::CursorOpen {
                id,
                state: cursor,
                reply,
            }) => {
                let probe = cursor_statement(&cursor, 0, 0);
                let result = runtime
                    .block_on(corro_agent::store::query(
                        handle.agent(),
                        probe.into_statement(),
                        Some(cursor.timeout),
                        1,
                        cursor.max_bytes,
                    ))
                    .map(|_| {
                        cursors.insert(id, cursor);
                    })
                    .map_err(|error| NativeError::new("sqlite", error.to_string()));
                let _ = reply.send(result);
            }
            Ok(Command::CursorFetch { id, reply }) => {
                let result = match cursors.get(&id) {
                    None => Err(NativeError::new("closed", "query cursor is closed")),
                    Some(cursor) => {
                        let statement = cursor_statement(cursor, cursor.batch_rows, cursor.offset);
                        runtime
                            .block_on(corro_agent::store::query(
                                handle.agent(),
                                statement.into_statement(),
                                Some(cursor.timeout),
                                cursor.batch_rows,
                                cursor.max_bytes,
                            ))
                            .map(|result| NativeBatch::from_query(result, cursor.batch_rows))
                            .map_err(|error| NativeError::new("sqlite", error.to_string()))
                    }
                };
                if let Ok(batch) = &result {
                    if batch.done {
                        cursors.remove(&id);
                    } else if let Some(cursor) = cursors.get_mut(&id) {
                        cursor.offset = cursor.offset.saturating_add(batch.rows.len());
                    }
                }
                let _ = reply.send(result);
            }
            Ok(Command::CursorClose(id)) => {
                cursors.remove(&id);
            }
            Ok(Command::Shutdown(reply)) => {
                shutdown_reply = reply;
                break;
            }
            Err(_) => break,
        }
    }

    cursors.clear();
    RUNNING.fetch_sub(1, Ordering::SeqCst);
    CLOSING.fetch_add(1, Ordering::SeqCst);
    if let Ok(mut shared) = state.lock() {
        shared.lifecycle = "closing".into();
    }
    let shutdown_result = runtime
        .block_on(handle.shutdown(Duration::from_millis(config.shutdown_timeout_ms)))
        .map_err(|error| NativeError::new("unrecoverable", error.to_string()));
    drop(runtime);
    CLOSING.fetch_sub(1, Ordering::SeqCst);
    if let Ok(mut shared) = state.lock() {
        match &shutdown_result {
            Ok(()) => shared.lifecycle = "closed".into(),
            Err(error) => {
                shared.lifecycle = "unrecoverable".into();
                shared.fatal = Some(error.message.clone());
            }
        }
    }
    OWNERS.fetch_sub(1, Ordering::SeqCst);
    if let Some(reply) = shutdown_reply {
        let _ = reply.send(shutdown_result);
    }
}

fn create_backup(
    agent: &corro_types::agent::Agent,
    destination: &str,
) -> Result<NativeBackup, NativeError> {
    let destination = PathBuf::from(destination);
    let parent = destination
        .parent()
        .ok_or_else(|| NativeError::new("invalid_config", "backup path has no parent"))?;
    fs::create_dir_all(parent).map_err(|error| {
        NativeError::new("backup", format!("cannot create backup parent: {error}"))
    })?;
    let staging = parent.join(format!(
        ".corrosionex-backup-{}-{}",
        std::process::id(),
        NEXT_CURSOR_ID.fetch_add(1, Ordering::SeqCst)
    ));
    let _ = fs::remove_file(&staging);
    let connection = agent
        .pool()
        .dedicated()
        .map_err(|error| NativeError::new("backup", error.to_string()))?;
    connection
        .execute("VACUUM INTO ?", [staging.to_string_lossy().as_ref()])
        .map_err(|error| NativeError::new("backup", format!("SQLite backup failed: {error}")))?;
    drop(connection);

    sanitize_backup(&staging)?;
    verify_database(&staging)?;
    fs::rename(&staging, &destination)
        .map_err(|error| NativeError::new("backup", format!("cannot publish backup: {error}")))?;
    let bytes = fs::metadata(&destination)
        .map_err(|error| NativeError::new("backup", error.to_string()))?
        .len();
    Ok(NativeBackup {
        path: destination.to_string_lossy().into_owned(),
        bytes,
        source_actor_id: agent.actor_id().to_string(),
        restore_identity: "fresh".into(),
    })
}

fn sanitize_backup(path: &Path) -> Result<(), NativeError> {
    let connection = rusqlite::Connection::open(path)
        .and_then(corro_types::sqlite::CrConn::init)
        .map_err(|error| NativeError::new("backup", format!("cannot open backup: {error}")))?;
    let tables = connection
        .prepare(
            "SELECT name FROM sqlite_schema WHERE type = 'table' AND name LIKE '%__crsql_clock'",
        )
        .and_then(|mut statement| {
            statement
                .query_map([], |row| row.get::<_, String>(0))?
                .collect::<rusqlite::Result<Vec<_>>>()
        })
        .map_err(|error| NativeError::new("backup", error.to_string()))?;
    let source_site: Option<Vec<u8>> = connection
        .query_row(
            "DELETE FROM crsql_site_id WHERE ordinal = 0 RETURNING site_id",
            [],
            |row| row.get(0),
        )
        .optional()
        .map_err(|error| NativeError::new("backup", error.to_string()))?;
    if let Some(site_id) = source_site {
        let ordinal: i64 = connection
            .query_row(
                "INSERT INTO crsql_site_id (site_id) VALUES (?) RETURNING ordinal",
                [&site_id],
                |row| row.get(0),
            )
            .map_err(|error| NativeError::new("backup", error.to_string()))?;
        for table in tables {
            connection
                .execute(
                    &format!("UPDATE \"{table}\" SET site_id = ? WHERE site_id = 0"),
                    [ordinal],
                )
                .map_err(|error| NativeError::new("backup", error.to_string()))?;
        }
    }
    connection
        .execute("DELETE FROM __corro_members", [])
        .map_err(|error| NativeError::new("backup", error.to_string()))?;
    let _ = connection.execute("DELETE FROM __corro_subs", []);
    connection
        .execute_batch("PRAGMA wal_checkpoint(TRUNCATE);")
        .map_err(|error| NativeError::new("backup", error.to_string()))?;
    Ok(())
}

fn verify_database(path: &Path) -> Result<(), NativeError> {
    let connection = rusqlite::Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )
    .map_err(|error| NativeError::new("restore", format!("cannot open snapshot: {error}")))?;
    let result: String = connection
        .query_row("PRAGMA quick_check", [], |row| row.get(0))
        .map_err(|error| {
            NativeError::new("restore", format!("snapshot verification failed: {error}"))
        })?;
    if result == "ok" {
        Ok(())
    } else {
        Err(NativeError::new("restore", "snapshot quick_check failed"))
    }
}

#[derive(Debug, NifMap)]
pub struct NativeRestore {
    pub path: String,
    pub bytes: u64,
    pub identity: String,
}

pub fn restore_database(destination: &str, backup: &str) -> Result<NativeRestore, NativeError> {
    let destination = canonical_database_path(destination)?;
    let keys = vec![format!("path:{}", destination.display())];
    reserve(&keys)?;
    let _guard = ReservationGuard { keys };
    let backup = PathBuf::from(backup)
        .canonicalize()
        .map_err(|error| NativeError::new("restore", format!("cannot open backup: {error}")))?;
    if destination == backup {
        return Err(NativeError::new(
            "invalid_config",
            "backup and destination paths must differ",
        ));
    }
    verify_database(&backup)?;
    let staging = destination.with_extension(format!(
        "restore-{}",
        NEXT_CURSOR_ID.fetch_add(1, Ordering::SeqCst)
    ));
    let _ = fs::remove_file(&staging);
    fs::copy(&backup, &staging)
        .map_err(|error| NativeError::new("restore", format!("cannot stage restore: {error}")))?;
    fs::File::open(&staging)
        .and_then(|file| file.sync_all())
        .map_err(|error| NativeError::new("restore", format!("cannot sync restore: {error}")))?;
    for suffix in ["-wal", "-shm"] {
        let _ = fs::remove_file(format!("{}{suffix}", destination.display()));
    }
    fs::rename(&staging, &destination)
        .map_err(|error| NativeError::new("restore", format!("cannot publish restore: {error}")))?;
    let bytes = fs::metadata(&destination)
        .map_err(|error| NativeError::new("restore", error.to_string()))?
        .len();
    Ok(NativeRestore {
        path: destination.to_string_lossy().into_owned(),
        bytes,
        identity: "fresh".into(),
    })
}

fn cursor_statement(cursor: &CursorState, limit: usize, offset: usize) -> NativeStatement {
    NativeStatement {
        sql: format!(
            "SELECT * FROM ({}) AS __corrosionex_stream LIMIT {limit} OFFSET {offset}",
            cursor.statement.sql
        ),
        params: cursor.statement.params.clone(),
    }
}

fn validate_config(config: &NativeConfig) -> Result<(), NativeError> {
    if config.path.is_empty() {
        return Err(NativeError::new(
            "invalid_config",
            "database path is required",
        ));
    }
    if config.command_queue == 0 || config.command_queue > 65_536 {
        return Err(NativeError::new(
            "invalid_config",
            "command_queue must be within 1..=65536",
        ));
    }
    if config.startup_timeout_ms == 0 || config.shutdown_timeout_ms == 0 {
        return Err(NativeError::new(
            "invalid_config",
            "timeouts must be positive",
        ));
    }
    let tls_pair = (
        config.tls_cert_file.is_some(),
        config.tls_key_file.is_some(),
    );
    if tls_pair.0 != tls_pair.1 {
        return Err(NativeError::new(
            "invalid_config",
            "TLS certificate and key must be configured together",
        ));
    }
    let client_pair = (
        config.tls_client_cert_file.is_some(),
        config.tls_client_key_file.is_some(),
    );
    if client_pair.0 != client_pair.1 {
        return Err(NativeError::new(
            "invalid_config",
            "mTLS client certificate and key must be configured together",
        ));
    }
    if !config.trusted_overlay && !tls_pair.0 {
        return Err(NativeError::new(
            "invalid_config",
            "TLS is required unless trusted_overlay is explicitly enabled",
        ));
    }
    if config.max_mtu.is_some_and(|mtu| mtu < 1200) {
        return Err(NativeError::new(
            "invalid_config",
            "max_mtu is below the QUIC minimum of 1200",
        ));
    }
    if config.idle_timeout_secs == 0 {
        return Err(NativeError::new(
            "invalid_config",
            "peer idle timeout must be positive",
        ));
    }
    if !(1..=22).contains(&config.compression_level) {
        return Err(NativeError::new(
            "invalid_config",
            "compression level must be within 1..=22",
        ));
    }
    Ok(())
}

fn canonical_database_path(path: &str) -> Result<PathBuf, NativeError> {
    let path = Path::new(path);
    let absolute = if path.is_absolute() {
        path.to_path_buf()
    } else {
        std::env::current_dir()
            .map_err(|error| NativeError::new("invalid_config", error.to_string()))?
            .join(path)
    };
    let parent = absolute
        .parent()
        .ok_or_else(|| NativeError::new("invalid_config", "database path has no parent"))?;
    std::fs::create_dir_all(parent).map_err(|error| {
        NativeError::new(
            "invalid_config",
            format!("cannot create database parent: {error}"),
        )
    })?;
    let parent = parent.canonicalize().map_err(|error| {
        NativeError::new(
            "invalid_config",
            format!("cannot canonicalize database parent: {error}"),
        )
    })?;
    let file = absolute
        .file_name()
        .ok_or_else(|| NativeError::new("invalid_config", "database path has no filename"))?;
    let canonical = parent.join(file);
    if canonical.is_dir() {
        return Err(NativeError::new(
            "invalid_config",
            "database path points to a directory",
        ));
    }
    Ok(canonical)
}

fn corrosion_config(config: &NativeConfig, db_path: &Path) -> Result<Config, NativeError> {
    let bind: SocketAddr = config
        .bind
        .parse()
        .map_err(|_| NativeError::new("invalid_config", "invalid peer bind address"))?;
    let mut builder = Config::builder()
        .db_path(db_path.to_string_lossy().into_owned())
        .gossip_addr(bind)
        .bootstrap(config.bootstrap.clone())
        .disable_gso(config.disable_gso)
        .compression(config.compression)
        .embedded();
    if let Some(mtu) = config.max_mtu {
        builder = builder.max_mtu(mtu);
    }
    if let Some(member_id) = config.member_id {
        builder = builder.member_id(MemberId(member_id));
    }
    for schema_path in &config.schema_paths {
        builder = builder.add_schema_path(schema_path.clone());
    }
    let mut built = builder
        .build()
        .map_err(|error| NativeError::new("invalid_config", error.to_string()))?;
    built.db.cache_size_kib = -config.cache_size_kib.abs();
    built.gossip.external_addr = config
        .advertise
        .as_deref()
        .map(str::parse)
        .transpose()
        .map_err(|_| NativeError::new("invalid_config", "invalid advertised peer address"))?;
    built.gossip.client_addr = config
        .client_bind
        .as_deref()
        .map(str::parse)
        .transpose()
        .map_err(|_| NativeError::new("invalid_config", "invalid peer client bind address"))?
        .unwrap_or(corro_types::config::DEFAULT_GOSSIP_CLIENT_ADDR);
    built.gossip.idle_timeout_secs = config.idle_timeout_secs;
    if let Some(compression) = built.gossip.compression.as_mut() {
        compression.level = config.compression_level;
    }
    built.gossip.plaintext = config.trusted_overlay;
    built.gossip.tls = match (&config.tls_cert_file, &config.tls_key_file) {
        (Some(cert_file), Some(key_file)) => Some(TlsConfig {
            cert_file: cert_file.into(),
            key_file: key_file.into(),
            ca_file: config.tls_ca_file.as_ref().map(Into::into),
            insecure: config.tls_insecure,
            client: match (&config.tls_client_cert_file, &config.tls_client_key_file) {
                (Some(cert_file), Some(key_file)) => Some(TlsClientConfig {
                    cert_file: cert_file.into(),
                    key_file: key_file.into(),
                }),
                _ => None,
            },
        }),
        _ => None,
    };
    Ok(built)
}

fn reservations() -> &'static Mutex<HashSet<String>> {
    RESERVATIONS.get_or_init(|| Mutex::new(HashSet::new()))
}

fn reserve(keys: &[String]) -> Result<(), NativeError> {
    let mut reserved = reservations()
        .lock()
        .map_err(|_| NativeError::new("fatal", "native reservation lock poisoned"))?;
    if let Some(key) = keys.iter().find(|key| reserved.contains(*key)) {
        return Err(NativeError::new(
            "already_open",
            format!("native ownership already reserved for {key}"),
        ));
    }
    reserved.extend(keys.iter().cloned());
    drop(reserved);
    Ok(())
}

#[derive(Debug, NifMap)]
pub struct Counters {
    pub resources: usize,
    pub owners: usize,
    pub running: usize,
    pub closing: usize,
    pub failed_startups: usize,
    pub cursors: usize,
    pub reservations: usize,
}

pub fn counters() -> Counters {
    Counters {
        resources: RESOURCES.load(Ordering::SeqCst),
        owners: OWNERS.load(Ordering::SeqCst),
        running: RUNNING.load(Ordering::SeqCst),
        closing: CLOSING.load(Ordering::SeqCst),
        failed_startups: FAILED.load(Ordering::SeqCst),
        cursors: CURSORS.load(Ordering::SeqCst),
        reservations: reservations().lock().map_or(0, |guard| guard.len()),
    }
}
