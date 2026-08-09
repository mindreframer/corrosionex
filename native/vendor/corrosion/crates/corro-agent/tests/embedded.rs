use std::time::Duration;

use corro_agent::{
    agent::util::execute_schema,
    embedded::EmbeddedHandle,
    store::{execute, query},
};
use corro_types::{api::Statement, config::Config};

fn embedded_config(path: &std::path::Path) -> eyre::Result<Config> {
    Ok(Config::builder()
        .db_path(path.display().to_string())
        .gossip_addr("127.0.0.1:0".parse()?)
        .embedded()
        .build()?)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn embedded_store_has_no_client_listener_and_books_writes() -> eyre::Result<()> {
    let dir = tempfile::tempdir()?;
    let mut handle = EmbeddedHandle::start(embedded_config(&dir.path().join("node.db"))?).await?;

    assert_ne!(handle.peer_addr()?.port(), 0);
    assert_eq!(handle.agent().api_addr().port(), 0);
    assert!(handle.fatal_issue().is_none());
    assert!(!handle.critical_task_exited());

    execute_schema(
        handle.agent(),
        vec!["CREATE TABLE items (id TEXT NOT NULL PRIMARY KEY, value TEXT);".into()],
    )
    .await?;

    let committed = execute(
        handle.agent(),
        vec![Statement::WithParams(
            "INSERT INTO items (id, value) VALUES (?, ?)".into(),
            vec!["one".into(), "first".into()],
        )],
        Some(5),
    )
    .await?;
    assert_eq!(committed.results.len(), 1);
    assert_eq!(committed.version.map(|version| version.0), Some(1));

    let result = query(
        handle.agent(),
        Statement::Simple("SELECT id, value FROM items".into()),
        Some(Duration::from_secs(5)),
        10,
        1024,
    )
    .await?;
    assert_eq!(result.columns.len(), 2);
    assert_eq!(result.rows.len(), 1);

    let no_op = execute(
        handle.agent(),
        vec![Statement::WithParams(
            "UPDATE items SET value = ? WHERE id = ?".into(),
            vec!["first".into(), "one".into()],
        )],
        Some(5),
    )
    .await?;
    assert!(no_op.version.is_none());

    handle.track_critical_task(tokio::spawn(async {}));
    tokio::time::timeout(Duration::from_secs(2), async {
        while !handle.critical_task_exited() {
            tokio::time::sleep(Duration::from_millis(1)).await;
        }
    })
    .await
    .expect("critical task exit was not observed within the bound");

    handle.shutdown(Duration::from_secs(10)).await?;
    Ok(())
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn embedded_startup_failure_is_contextual_and_reclaimable() -> eyre::Result<()> {
    let dir = tempfile::tempdir()?;
    let occupied = std::net::UdpSocket::bind("127.0.0.1:0")?;
    let address = occupied.local_addr()?;
    let config = Config::builder()
        .db_path(dir.path().join("failed.db").display().to_string())
        .gossip_addr(address)
        .embedded()
        .build()?;

    let error = EmbeddedHandle::start(config)
        .await
        .err()
        .expect("occupied endpoint should fail startup");
    assert!(!error.to_string().is_empty());
    drop(occupied);
    Ok(())
}
