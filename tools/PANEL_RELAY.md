# Private panel access through an enabled peer

Android uses the rendezvous directory in
`Frontend/app/src/main/assets/panel_rendezvous.json`. It lists the coordinator
TLS certificates, enrolled panel IPs and rendezvous tokens. The app enrolls as
a peer while the VPN is running and stores the opt-out on the device. Peers
connect only to the enrolled panel's HTTPS port. Panel login and TLS validation
still take place between the panel and its client.

The rendezvous tokens select a queue and role. They are distributed in Android
builds, so panel authentication must never rely on them.


This is a standalone Linux/macOS testable transport for CSQTTR panel
administration. It requires a **self-hosted broker** and at least one peer who
explicitly opts in. It does not enroll anyone on first launch, implement
peer discovery with Google, or reuse the subscription GET relay. It is
broker-assisted, not decentralized. The broker and peer carry the panel's
end-to-end HTTPS stream as opaque TLS records; neither needs the panel login,
cookies, or request data. The peer does learn the panel IP, and the panel sees
the peer's IP. Nothing is anonymously published.

Requires Python 3.10+ and a valid broker TLS certificate (a deployment-specific
CA file is supported). The panel must present a certificate trusted for the
exact hostname used by the owner. Never disable verification. Prefer a normal
HTTPS DNS name rather than a self-signed certificate. The peer administrator
must verify the destination IP independently and update it when it changes.

Generate two different secrets **on your machine** with
`python3 -c 'import secrets; print(secrets.token_urlsafe(32))'`. Put
each configuration in a separate file with mode 0600. Replace the placeholders
below. No credentials in Git, APKs, command arguments, or URL query parameters.

Broker:
```json
{
  "listen_host": "0.0.0.0",
  "listen_port": 8443,
  "certificate": "/etc/ssl/broker-fullchain.pem",
  "private_key": "/etc/ssl/broker-key.pem",
  "panels": {"my-panel": {"owner": "<OWNER_TOKEN>", "peer": "<PEER_TOKEN>"}}
}
```

Peer (start only if its operator agrees to share the network connection with
this panel; stop the process, remove the broker token, or set
`enabled: false` and restart to revoke it):
```json
{
  "enabled": true,
  "broker_host": "broker.example.org",
  "broker_port": 8443,
  "alias": "my-panel",
  "token": "<PEER_TOKEN>",
  "panel_ip": "<PINNED_PUBLIC_IP>",
  "panel_port": 443
}
```

Owner:
```json
{
  "broker_host": "broker.example.org",
  "broker_port": 8443,
  "alias": "my-panel",
  "token": "<OWNER_TOKEN>",
  "panel_authority": "panel.example.org:443",
  "listen_port": 18743
}
```

Run `python3 tools/panel_relay.py hub broker.json`,
`python3 tools/panel_relay.py peer peer.json`, and
`python3 tools/panel_relay.py owner owner.json` on their respective machines.
The owner exposes a loopback-only CONNECT listener restricted to the configured
authority. Do not bind it to a reachable interface. Set an HTTP proxy of
`127.0.0.1:18743` in the panel client, or test a defensive read without
credentials:

```sh
curl --proxy http://127.0.0.1:18743 https://panel.example.org/
```

The relay does not rewrite HTTP headers or inspect requests, does not relay
arbitrary URLs, and does not add a duplicate /p2p panel API. Panel-side
authorization stays in the existing HTTPS API. Each broker alias has separate
owner/peer credentials; all peers assigned to one alias must be configured
for that same exact origin. The owner should trust approved peers to provide
network availability only, never to authenticate the destination. Broker
limits and deadlines are intentionally modest; place it behind appropriate
TLS listener/network rate limits for Internet use.

Test with `python3 tools/test_panel_relay.py` (requires OpenSSL and curl).
The test uses a local certificate and mock server; loopback pinning is
injected only in the fixture, never accepted in normal configuration.

## Android beta

For a private deployment, enter the broker's trusted TLS hostname/port, panel
alias and separate role token. In **Мои серверы → [server]**, turn on
**Использовать P2P** and sign in to the normal panel. The endpoint must match
the one assigned to that alias. Direct HTTPS is never used as a fallback when
P2P is selected. In app settings a volunteer explicitly approves a single
pinned public IPv4/HTTPS port. It will only connect while CSQTTR VPN is running.
Closing the UI process disables the volunteer, and credentials are only kept
in memory. This beta does not deploy a coordinator automatically or expose a
parallel /p2p admin API.

For self-signed panels, verify the leaf fingerprint through an already trusted
SSH session before entering it in the app. Run
`openssl x509 -in /path/to/web_cert.pem -noout -fingerprint -sha256` on the
panel host. Do not copy a fingerprint shown by an untrusted browser session;
renewing the server certificate requires verifying the new fingerprint.
