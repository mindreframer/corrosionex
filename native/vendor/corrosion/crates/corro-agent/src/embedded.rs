//! Programmatic lifecycle for the client-API-free Corrosion runtime.

use std::{sync::atomic::Ordering, time::Duration};

use corro_types::{agent::Agent, config::Config};
use tokio::{sync::mpsc, task::JoinHandle};
use tripwire::Tripwire;

use crate::{agent::start_embedded_with_config, transport::Transport};

/// An owned embedded Corrosion runtime handle.
pub struct EmbeddedHandle {
    agent: Agent,
    _transport: Transport,
    shutdown_tx: mpsc::Sender<()>,
    tripwire_worker: JoinHandle<()>,
    critical_handles: Vec<JoinHandle<()>>,
    pending_baseline: usize,
}

impl EmbeddedHandle {
    /// Start SQLite/CR-SQLite, SWIM, QUIC, broadcast, apply, and sync tasks.
    pub async fn start(config: Config) -> eyre::Result<Self> {
        let pending_baseline = spawn::PENDING_HANDLES.load(Ordering::SeqCst);
        let (tripwire, worker, shutdown_tx) = Tripwire::new_simple();
        let tripwire_worker = tokio::spawn(worker);
        let (agent, _bookie, transport, critical_handles) =
            start_embedded_with_config(config, tripwire).await?;

        Ok(Self {
            agent,
            _transport: transport,
            shutdown_tx,
            tripwire_worker,
            critical_handles,
            pending_baseline,
        })
    }

    /// Return the fully initialized Corrosion agent/store.
    pub fn agent(&self) -> &Agent {
        &self.agent
    }

    /// Return the bound UDP/QUIC peer address.
    pub fn peer_addr(&self) -> std::io::Result<std::net::SocketAddr> {
        Ok(self.agent.gossip_addr())
    }

    /// Return a redacted fatal reason, if a critical database issue was seen.
    pub fn fatal_issue(&self) -> Option<&str> {
        self.agent.fatal_issue()
    }

    /// Report whether any directly tracked critical task exited unexpectedly.
    pub fn critical_task_exited(&self) -> bool {
        self.critical_handles.iter().any(JoinHandle::is_finished)
            && !self.agent.shutdown_token().is_cancelled()
    }

    /// Add an embedding-layer critical task to lifecycle monitoring.
    pub fn track_critical_task(&mut self, handle: JoinHandle<()>) {
        self.critical_handles.push(handle);
    }

    /// Programmatically cancel and await the owned critical task set.
    pub async fn shutdown(mut self, deadline: Duration) -> Result<(), ShutdownError> {
        let _ = self.shutdown_tx.send(()).await;
        let wait = async {
            let _ = (&mut self.tripwire_worker).await;
            for handle in self.critical_handles.drain(..) {
                handle.await.map_err(ShutdownError::Task)?;
            }
            self.agent.subs_manager().drop_handles().await;
            self.await_task_quiescence().await;
            Ok(())
        };
        tokio::time::timeout(deadline, wait)
            .await
            .map_err(|_| ShutdownError::Timeout(deadline))?
    }

    async fn await_task_quiescence(&self) {
        let mut previous = usize::MAX;
        let mut stable_rounds = 0;
        loop {
            let pending = spawn::PENDING_HANDLES.load(Ordering::SeqCst);
            if pending <= self.pending_baseline || stable_rounds >= 3 {
                break;
            }
            if pending == previous {
                stable_rounds += 1;
            } else {
                stable_rounds = 0;
                previous = pending;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
    }
}

#[derive(Debug, thiserror::Error)]
pub enum ShutdownError {
    #[error("critical Corrosion task failed: {0}")]
    Task(#[from] tokio::task::JoinError),
    #[error("embedded Corrosion shutdown exceeded {0:?}")]
    Timeout(Duration),
}
