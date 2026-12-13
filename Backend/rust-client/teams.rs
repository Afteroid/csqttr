//! VK Teams (Workspace) TURN credentials.
//!
//! The flow is a direct Rust port of `docs/teams_test.py`:
//! guest -> startSession -> okcalls.getAuthToken -> auth.anonymLogin ->
//! vchat.startConversation. Every call creates exactly one guest and one
//! conversation, and the reply carries a ready-to-use TURN allocation.

use crate::{
    auth::{TurnCredentials, check_ok_error, parse_turn_credentials},
    dns,
    profiles::Profile,
};
use anyhow::{Context, Result, bail};
use primp::{Client, header};
use serde_json::{Value, json};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use url::form_urlencoded;
use uuid::Uuid;

const TEAMS_BASE: &str = "https://u.myteam.vmailru.net";
const OKCDN_ENDPOINT: &str = "https://calls.okcdn.ru/fb.do";
const OKCDN_APP_KEY: &str = "CIAPPDKGDIHBABABA";
const TEAMS_SESSION_KEY: &str = "ic1zmlWFTdkiTnkL";
const TEAMS_ASSERT_CAPS: &str =
    "094613584C7F11D18222444553540000,0946135C4C7F11D18222444553540000";
const TEAMS_USER_AGENT: &str = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 \
     (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

/// Fetches one fresh TURN allocation from VK Teams.
///
/// `stream_id` is only used for logging; the credential itself is independent
/// of any VK Calls join link.
pub async fn fetch_credentials(profile: &Profile, stream_id: usize) -> Result<TurnCredentials> {
    let client = build_client(profile)?;
    let device_id = Uuid::new_v4().to_string();
    let started_at = unix_seconds();

    let guest = post_json(
        &client,
        &format!("{TEAMS_BASE}/api/v149/rapi/auth/guest"),
        &json!({
            "reqId": format!("78200-{started_at}"),
            "params": {
                "name": "Test Guest",
                "scopes": ["calls/probe"],
            },
        }),
        &[],
    )
    .await
    .context("VK Teams: auth/guest")?;
    check_teams_status(&guest, "auth/guest")?;
    let guest_token = need_string(&guest, "token", "auth/guest")?;
    let guest_sn = need_string(&guest, "sn", "auth/guest")?;
    crate::log_error!(
        "[STREAM {stream_id}] [VK Teams] guest OK: token {} chars, sn {} chars",
        guest_token.len(),
        guest_sn.len()
    );

    let session = post_form(
        &client,
        &format!("{TEAMS_BASE}/api/v149/wim/aim/startSession"),
        &[
            ("ts", started_at.to_string()),
            ("a", guest_token.clone()),
            ("userSn", guest_sn),
            ("k", TEAMS_SESSION_KEY.to_owned()),
            ("view", "online".to_owned()),
            ("clientName", "webVKTeams".to_owned()),
            ("language", "en-US".to_owned()),
            ("deviceId", device_id.clone()),
            ("sessionTimeout", "2592000".to_owned()),
            ("assertCaps", TEAMS_ASSERT_CAPS.to_owned()),
            ("events", "myInfo,presence,webrtcMsg".to_owned()),
        ],
        &[],
    )
    .await
    .context("VK Teams: wim/aim/startSession")?;
    let aimsid = need_string(&session, "aimsid", "wim/aim/startSession")?;
    crate::log_error!(
        "[STREAM {stream_id}] [VK Teams] startSession OK: aimsid {} chars",
        aimsid.len()
    );

    let auth = post_json(
        &client,
        &format!("{TEAMS_BASE}/api/v149/rapi/okcalls/getAuthToken"),
        &json!({
            "reqId": format!("10711-{started_at}"),
            "aimsid": aimsid,
        }),
        &[("X-Teams-Aimsid", aimsid.as_str())],
    )
    .await
    .context("VK Teams: okcalls/getAuthToken")?;
    check_teams_status(&auth, "okcalls/getAuthToken")?;
    let auth_token = need_string(&auth, "token", "okcalls/getAuthToken")?;
    crate::log_error!(
        "[STREAM {stream_id}] [VK Teams] getAuthToken OK: token {} chars",
        auth_token.len()
    );

    let session_data = serde_json::to_string(&json!({
        "version": 3,
        "device_id": device_id,
        "client_version": "1.1",
        "client_type": "SDK_JS",
        "auth_token": auth_token,
    }))
    .context("VK Teams: session_data JSON")?;
    let login = post_form(
        &client,
        OKCDN_ENDPOINT,
        &[
            ("method", "auth.anonymLogin".to_owned()),
            ("application_key", OKCDN_APP_KEY.to_owned()),
            ("format", "JSON".to_owned()),
            ("session_data", session_data),
        ],
        &[],
    )
    .await
    .context("VK Teams: auth.anonymLogin")?;
    check_ok_error(&login)?;
    let session_key = need_string(&login, "session_key", "auth.anonymLogin")?;
    crate::log_error!(
        "[STREAM {stream_id}] [VK Teams] anonymLogin OK: session_key {} chars",
        session_key.len()
    );

    let conversation_id = Uuid::new_v4().to_string();
    let conversation = post_form(
        &client,
        OKCDN_ENDPOINT,
        &[
            ("method", "vchat.startConversation".to_owned()),
            ("application_key", OKCDN_APP_KEY.to_owned()),
            ("format", "JSON".to_owned()),
            ("session_key", session_key),
            ("anonymToken", auth_token),
            ("conversationId", conversation_id),
            ("isVideo", "false".to_owned()),
            ("protocolVersion", "6".to_owned()),
            ("createJoinLink", "true".to_owned()),
        ],
        &[],
    )
    .await
    .context("VK Teams: vchat.startConversation")?;
    check_ok_error(&conversation)?;
    let credentials = parse_turn_credentials(&conversation)
        .context("VK Teams: vchat.startConversation has no usable turn_server")?;
    crate::log_error!(
        "[STREAM {stream_id}] [VK Teams] SUCCESS: TURN urls={}",
        credentials.server_addresses.len()
    );
    Ok(credentials)
}

fn build_client(profile: &Profile) -> Result<Client> {
    let mut client = Client::builder()
        .impersonate(profile.impersonate)
        .impersonate_os(profile.os)
        .timeout(Duration::from_secs(20))
        .redirect(primp::redirect::Policy::limited(10))
        .dns_resolver(dns::global())
        .build()
        .context("VK Teams: failed to initialize HTTP client")?;
    client.headers_mut().clear();
    Ok(client)
}

fn base_headers(
    content_type: &'static str,
    extra: &[(&str, &str)],
) -> Result<header::HeaderMap> {
    let mut headers = header::HeaderMap::with_capacity(4 + extra.len());
    headers.insert(
        header::ORIGIN,
        header::HeaderValue::from_static("https://myteam.mail.ru"),
    );
    headers.insert(
        header::REFERER,
        header::HeaderValue::from_static("https://myteam.mail.ru/"),
    );
    headers.insert(
        header::USER_AGENT,
        header::HeaderValue::from_static(TEAMS_USER_AGENT),
    );
    headers.insert(
        header::CONTENT_TYPE,
        header::HeaderValue::from_static(content_type),
    );
    for (name, value) in extra {
        headers.insert(
            header::HeaderName::from_bytes(name.as_bytes())
                .with_context(|| format!("VK Teams: invalid header name {name}"))?,
            header::HeaderValue::from_str(value)
                .with_context(|| format!("VK Teams: invalid header value for {name}"))?,
        );
    }
    Ok(headers)
}

async fn post_json(
    client: &Client,
    url: &str,
    body: &Value,
    extra: &[(&str, &str)],
) -> Result<Value> {
    let payload = serde_json::to_vec(body).context("VK Teams: encode JSON body")?;
    let response = client
        .post(url)
        .headers(base_headers("application/json", extra)?)
        .body(payload)
        .send()
        .await
        .with_context(|| format!("VK Teams: POST {url}"))?;
    decode(response, url).await
}

async fn post_form(
    client: &Client,
    url: &str,
    fields: &[(&str, String)],
    extra: &[(&str, &str)],
) -> Result<Value> {
    let payload = {
        let mut encoder = form_urlencoded::Serializer::new(String::new());
        for (name, value) in fields {
            encoder.append_pair(name, value);
        }
        encoder.finish()
    };
    let response = client
        .post(url)
        .headers(base_headers(
            "application/x-www-form-urlencoded",
            extra,
        )?)
        .body(payload)
        .send()
        .await
        .with_context(|| format!("VK Teams: POST {url}"))?;
    decode(response, url).await
}

async fn decode(response: primp::Response, url: &str) -> Result<Value> {
    let status = response.status();
    let body = response
        .bytes()
        .await
        .with_context(|| format!("VK Teams: read response from {url}"))?;
    let snippet = String::from_utf8_lossy(body.get(..body.len().min(300)).unwrap_or_default());
    let value: Value = serde_json::from_slice(&body)
        .with_context(|| format!("VK Teams: {url} returned HTTP {status}, not JSON: {snippet}"))?;
    if !status.is_success() {
        bail!("VK Teams: {url} returned HTTP {status}: {snippet}");
    }
    Ok(value)
}

fn check_teams_status(response: &Value, step: &str) -> Result<()> {
    let Some(code) = response
        .get("status")
        .and_then(|status| status.get("code"))
        .and_then(Value::as_i64)
    else {
        return Ok(());
    };
    if code == 20000 {
        return Ok(());
    }
    let message = find_value(response, "message")
        .or_else(|| find_value(response, "error"))
        .and_then(Value::as_str)
        .unwrap_or_default();
    bail!("VK Teams: {step} status={code} {message}");
}

/// First non-empty value of `key` anywhere in the reply, mirroring the probe's
/// `find()` helper.
fn find_value<'a>(value: &'a Value, key: &str) -> Option<&'a Value> {
    match value {
        Value::Object(map) => {
            if let Some(found) = map.get(key).filter(|found| is_present(found)) {
                return Some(found);
            }
            map.values().find_map(|item| find_value(item, key))
        }
        Value::Array(items) => items.iter().find_map(|item| find_value(item, key)),
        _ => None,
    }
}

fn is_present(value: &Value) -> bool {
    match value {
        Value::Null => false,
        Value::String(text) => !text.is_empty(),
        Value::Array(items) => !items.is_empty(),
        Value::Object(map) => !map.is_empty(),
        _ => true,
    }
}

fn need_string(response: &Value, key: &str, step: &str) -> Result<String> {
    find_value(response, key)
        .and_then(Value::as_str)
        .filter(|value| !value.is_empty())
        .map(str::to_owned)
        .with_context(|| format!("VK Teams: no {key} in {step} reply"))
}

fn unix_seconds() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_secs().min(i64::MAX as u64) as i64)
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recursive_lookup_matches_probe_semantics() {
        let reply = json!({
            "status": {"code": 20000},
            "results": {"sn": "guest@example", "token": "abc"},
            "nested": [{"turn_server": {"username": "u"}}],
        });
        assert_eq!(
            find_value(&reply, "token").and_then(Value::as_str),
            Some("abc")
        );
        assert_eq!(
            find_value(&reply, "sn").and_then(Value::as_str),
            Some("guest@example")
        );
        assert!(find_value(&reply, "missing").is_none());
        assert_eq!(
            find_value(&reply, "username").and_then(Value::as_str),
            Some("u")
        );
    }

    #[test]
    fn empty_values_are_skipped_like_the_probe() {
        let reply = json!({"a": "", "b": {"token": "real"}});
        assert_eq!(
            find_value(&reply, "token").and_then(Value::as_str),
            Some("real")
        );
    }

    #[tokio::test]
    #[ignore = "network: creates one real VK Teams guest and conversation"]
    async fn fetches_real_vk_teams_turn_credentials() {
        let profile = crate::profiles::random_profile("chrome");
        let credentials = fetch_credentials(&profile, 1)
            .await
            .expect("VK Teams should return TURN credentials");
        assert!(!credentials.username.is_empty());
        assert!(!credentials.password.is_empty());
        assert!(!credentials.server_addresses.is_empty());
    }
}
