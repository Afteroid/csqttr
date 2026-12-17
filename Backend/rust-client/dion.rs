// Dion authentication and TURN credential provider for csqttr
use anyhow::{Context, Result, bail};
use reqwest::{Client, ClientBuilder, cookie::Jar};
use serde::{Deserialize, Serialize};
use std::{path::PathBuf, sync::Arc, time::{Duration, SystemTime, UNIX_EPOCH}};
use tokio::process::Command;
use uuid::Uuid;

const DION_API_BASE: &str = "https://api.dion.ru";
const DION_AUTH_URL: &str = "https://dion.ru/auth";
const DION_AUTH_BINARY: &str = "dion-auth";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DionProvider { Dion }

impl DionProvider {
    pub fn parse(value: &str) -> Result<Self> {
        match value.trim().to_ascii_lowercase().as_str() { "dion" => Ok(Self::Dion), other => bail!("[КЛИЕНТ] Неизвестный Dion provider: {other}") }
    }
    pub fn as_str(self) -> &'static str { "dion" }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DionTurnCredentials {
    pub username: String, pub password: String, pub server_addresses: Vec<String>,
    pub quota_key: Option<String>, pub refresh_after: Option<u64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct DionSession { authorization_id: String, token: String, expires_at: u64, user_id: String }

#[derive(Deserialize)] struct DionTokenResponse { access_token: String, authorization_id: String, expires_in: u64, user_id: String }
#[derive(Deserialize)] struct DionTurnResponse { turn_servers: Vec<DionTurnServer>, quota_key: Option<String>, refresh_after: Option<u64> }
#[derive(Deserialize)] struct DionTurnServer { address: String, addresses: Option<Vec<String>>, username: String, password: String, region: Option<String>, transport: Option<String> }

pub struct DionAuth { client: Client, session_path: PathBuf, session: Option<DionSession>, use_srtp: bool, custom_turn_server: Option<String> }

impl DionAuth {
    pub async fn new(data_dir: PathBuf, use_srtp: bool, custom_turn_server: Option<String>) -> Result<Self> {
        let cookie_jar = Arc::new(Jar::default());
        let client = ClientBuilder::new().cookie_provider(cookie_jar).timeout(Duration::from_secs(30)).build()?;
        let session_path = data_dir.join("dion-session.json");
        let session = if session_path.exists() {
            let content = tokio::fs::read_to_string(&session_path).await?;
            let s: DionSession = serde_json::from_str(&content)?;
            let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
            if s.expires_at > now { Some(s) } else { None }
        } else { None };
        Ok(Self { client, session_path, session, use_srtp, custom_turn_server })
    }

    pub fn is_authenticated(&self) -> bool { self.session.is_some() }
    pub fn authorization_id(&self) -> Option<String> { self.session.as_ref().map(|s| s.authorization_id.clone()) }

    pub async fn authenticate_desktop(&mut self) -> Result<()> {
        let config = serde_json::json!({ "client_id": "csqtt", "redirect_uri": "dion-auth://callback", "scopes": "openid profile email turn", "state": Uuid::new_v4().to_string(), "data_dir": self.session_path.parent().unwrap().to_string_lossy(), "headless": true, "timeout_secs": 120 });
        let config_json = serde_json::to_string(&config)?;
        let binary_path = find_dion_auth_binary()?;
        let mut cmd = Command::new(&binary_path);
        cmd.stdin(std::process::Stdio::piped()).stdout(std::process::Stdio::piped()).stderr(std::process::Stdio::piped());
        let mut child = cmd.spawn().context("Failed to spawn dion-auth")?;
        if let Some(mut stdin) = child.stdin.take() { use tokio::io::AsyncWriteExt; stdin.write_all(config_json.as_bytes()).await?; stdin.shutdown().await?; }
        let output = child.wait_with_output().await.context("dion-auth process failed")?;
        if !output.status.success() { bail!("[DION] Auth failed: {}", String::from_utf8_lossy(&output.stderr)); }
        let result: DionAuthResult = serde_json::from_str(&String::from_utf8_lossy(&output.stdout))?;
        if !result.success { bail!("[DION] Auth failed: {}", result.error.unwrap_or_default()); }
        let session = DionSession { authorization_id: result.authorization_id.unwrap(), token: result.token.unwrap(), expires_at: result.expires_at.unwrap() as u64, user_id: result.user_id.unwrap() };
        self.save_session(&session).await?; self.session = Some(session); Ok(())
    }

    pub fn authenticate_mobile_url(&self) -> String { format!("{}?client=csqtt&redirect=csqtt://dion-callback", DION_AUTH_URL) }

    pub async fn handle_mobile_callback(&mut self, code: &str) -> Result<()> {
        let token_resp = self.exchange_code(code).await?;
        let session = DionSession { authorization_id: token_resp.authorization_id, token: token_resp.access_token, expires_at: SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs() + token_resp.expires_in, user_id: token_resp.user_id };
        self.save_session(&session).await?; self.session = Some(session); Ok(())
    }

    async fn exchange_code(&self, code: &str) -> Result<DionTokenResponse> {
        let resp = self.client.post(&format!("{}/oauth/token", DION_API_BASE)).json(&serde_json::json!({"code": code, "client_id": "csqtt", "redirect_uri": "dion-auth://callback", "grant_type": "authorization_code"})).send().await?.error_for_status()?;
        Ok(resp.json().await?)
    }

    async fn save_session(&self, session: &DionSession) -> Result<()> {
        let content = serde_json::to_string_pretty(session)?;
        if let Some(parent) = self.session_path.parent() { tokio::fs::create_dir_all(parent).await?; }
        tokio::fs::write(&self.session_path, content).await?; Ok(())
    }

    pub async fn get_turn_credentials(&self, peer: &str) -> Result<DionTurnCredentials> {
        let session = self.session.as_ref().ok_or_else(|| anyhow::anyhow!("[DION] Not authenticated"))?;
        let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
        if session.expires_at <= now { bail!("[DION] Session expired"); }
        if let Some(custom) = &self.custom_turn_server { return Ok(DionTurnCredentials { username: "custom".into(), password: "custom".into(), server_addresses: vec![custom.clone()], quota_key: None, refresh_after: None }); }
        let resp = self.client.post(&format!("{}/v1/turn/allocate", DION_API_BASE)).bearer_auth(&session.token).json(&serde_json::json!({"authorization_id": session.authorization_id, "peer": peer, "use_srtp": self.use_srtp})).send().await?;
        if resp.status() == 401 { bail!("[DION] Session expired"); } if resp.status() == 429 { bail!("[DION] Quota exceeded"); }
        let turn_resp: DionTurnResponse = resp.error_for_status()?.json().await?;
        if turn_resp.turn_servers.is_empty() { bail!("[DION] No TURN servers"); }
        let server = &turn_resp.turn_servers[0];
        let mut addrs = server.addresses.clone().unwrap_or_else(|| vec![server.address.clone()]);
        if !addrs.contains(&server.address) { addrs.insert(0, server.address.clone()); }
        Ok(DionTurnCredentials { username: server.username.clone(), password: server.password.clone(), server_addresses: addrs, quota_key: turn_resp.quota_key, refresh_after: turn_resp.refresh_after })
    }

    pub async fn logout(&mut self) -> Result<()> { self.session = None; if self.session_path.exists() { tokio::fs::remove_file(&self.session_path).await?; } Ok(()) }
}

#[derive(Deserialize)] struct DionAuthResult { success: bool, authorization_id: Option<String>, token: Option<String>, expires_at: Option<i64>, user_id: Option<String>, error: Option<String> }

fn find_dion_auth_binary() -> Result<PathBuf> {
    let current = std::env::current_dir()?; let binary = if cfg!(windows) { "dion-auth.exe" } else { "dion-auth" };
    for path in [current.join(binary), std::env::current_exe()?.parent().unwrap().join(binary), PathBuf::from("/usr/local/bin").join(binary), PathBuf::from("/usr/bin").join(binary)] { if path.exists() { return Ok(path); } }
    if let Ok(path) = which::which(binary) { return Ok(path); }
    bail!("[DION] dion-auth binary not found")
}
