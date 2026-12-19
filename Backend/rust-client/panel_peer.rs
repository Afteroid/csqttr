use std::{
    collections::BTreeMap,
    net::{IpAddr, Ipv4Addr},
    path::PathBuf,
    sync::Arc,
    time::Duration,
};

use serde::Deserialize;
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader, copy_bidirectional},
    net::TcpStream,
    task::JoinSet,
    time::{sleep, timeout},
};
use tokio_util::sync::CancellationToken;
use turn_rustls::{
    ClientConfig, RootCertStore,
    pki_types::{CertificateDer, ServerName, pem::PemObject},
};
use turn_tokio_rustls::TlsConnector;

#[derive(Deserialize)]
struct Directory {
    nodes: Vec<Node>,
    panels: BTreeMap<String, Panel>,
}

#[derive(Deserialize)]
struct Node {
    host: Ipv4Addr,
    port: u16,
    certificate: String,
}

#[derive(Deserialize)]
struct Panel {
    host: Ipv4Addr,
    peer: String,
}

const CONNECT_LIMIT: Duration = Duration::from_secs(8);
const CHECK_INTERVAL: Duration = Duration::from_secs(1);

pub async fn run(path: PathBuf, cancel: CancellationToken) {
    let Some(directory) = std::fs::read(&path)
        .ok()
        .and_then(|bytes| serde_json::from_slice::<Directory>(&bytes).ok())
    else {
        return;
    };
    if directory.nodes.is_empty() || directory.nodes.len() > 8 || directory.panels.len() > 16 {
        return;
    }
    let directory = Arc::new(directory);
    let disabled = path.with_file_name("p2p-disabled");
    loop {
        if !wait_enabled(&disabled, &cancel).await {
            return;
        }
        let mut tasks = JoinSet::new();
        for alias in directory.panels.keys().cloned() {
            let directory = directory.clone();
            tasks.spawn(async move { volunteer(&directory, &alias).await });
        }
        while !disabled.exists() && !cancel.is_cancelled() {
            tokio::select! {
                _ = cancel.cancelled() => break,
                _ = sleep(CHECK_INTERVAL) => {}
            }
        }
        tasks.shutdown().await;
    }
}

async fn wait_enabled(marker: &std::path::Path, cancel: &CancellationToken) -> bool {
    while marker.exists() {
        tokio::select! {
            _ = cancel.cancelled() => return false,
            _ = sleep(CHECK_INTERVAL) => {}
        }
    }
    !cancel.is_cancelled()
}

async fn volunteer(directory: &Directory, alias: &str) {
    let panel = &directory.panels[alias];
    if !valid_control(alias)
        || !valid_control(&panel.peer)
        || panel.host.is_private()
        || panel.host.is_loopback()
        || panel.host.is_link_local()
        || panel.host.is_multicast()
        || panel.host.is_unspecified()
    {
        return;
    }
    loop {
        for node in &directory.nodes {
            if relay(node, alias, panel).await.is_ok() {
                sleep(Duration::from_millis(250)).await;
                break;
            }
        }
        sleep(Duration::from_secs(2)).await;
    }
}

fn valid_control(text: &str) -> bool {
    !text.is_empty()
        && text.len() <= 128
        && text
            .bytes()
            .all(|letter| letter.is_ascii_alphanumeric() || matches!(letter, b'-' | b'_'))
}

async fn relay(node: &Node, alias: &str, panel: &Panel) -> anyhow::Result<()> {
    let mut roots = RootCertStore::empty();
    roots.add(CertificateDer::from_pem_slice(node.certificate.as_bytes())?)?;
    let connector = TlsConnector::from(Arc::new(
        ClientConfig::builder()
            .with_root_certificates(roots)
            .with_no_client_auth(),
    ));
    let mut socket = timeout(CONNECT_LIMIT, async {
        let socket = TcpStream::connect((node.host, node.port)).await?;
        connector
            .connect(ServerName::IpAddress(IpAddr::V4(node.host).into()), socket)
            .await
    })
    .await??;
    socket
        .write_all(format!("peer {alias} {}\n", panel.peer).as_bytes())
        .await?;

    // Read exactly the handshake bytes. The next bytes belong to the owner's TLS stream.
    let mut reader = BufReader::with_capacity(3, &mut socket);
    let mut response = [0; 3];
    for byte in &mut response {
        *byte = timeout(Duration::from_secs(160), async {
            let bytes = reader.fill_buf().await?;
            let first = bytes
                .first()
                .copied()
                .ok_or(std::io::ErrorKind::UnexpectedEof)?;
            reader.consume(1);
            Ok::<_, std::io::Error>(first)
        })
        .await??;
    }
    anyhow::ensure!(&response == b"OK\n", "rendezvous rejected");
    let mut upstream = match timeout(CONNECT_LIMIT, TcpStream::connect((panel.host, 443))).await {
        Ok(Ok(stream)) => stream,
        _ => {
            socket.write_all(b"REJECTED\n").await?;
            anyhow::bail!("panel unavailable");
        }
    };
    socket.write_all(b"OK\n").await?;
    timeout(
        Duration::from_secs(120),
        copy_bidirectional(&mut socket, &mut upstream),
    )
    .await??;
    Ok(())
}
