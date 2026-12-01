# Security hardening — how JellsTrip was locked down (Nov 2026)

## Threat model
- The server holds personal data (photos, passwords, messages, files) and runs ~70 containers.
- Family devices share the home Wi-Fi; friends get limited Tailscale access for media.
- Goal: **only my own devices reach anything sensitive**, nothing is exposed to the internet except one
  purpose-built page, and I'm told immediately when something unusual happens.

## 1. Audit first
Inventory of every container's published ports, every site behind the reverse proxy, every mounted
docker.sock and every secret in the compose file. Findings drove the order of the work below.

## 2. Firewalls without locking myself out
- iptables rules on the Proxmox host, the DNS container and the Docker container, written as separate
  chains per traffic source (Wi-Fi, tailnet owner devices, tailnet shared users, containers).
- **Observe-only first:** logging rules recorded real traffic for a day to see what legitimately flows.
- **Enforce with an automatic rollback:** the apply script restores the previous rules after 4 minutes
  unless the new ones are explicitly confirmed — a bad rule can't strand a headless server.
- Persisted by a systemd unit; dropped packets are logged with a prefix for review.
- Result: from Wi-Fi only the reverse proxy and a handful of media/LAN ports answer; admin UIs, MCP
  servers, databases and the device hub are reachable only from my own devices.

## 3. Identity-based access
- My devices reach the server directly over Tailscale, so the reverse proxy sees each device's stable
  tailnet address. A Caddy snippet allows only those addresses on 27 sensitive sites; everyone else gets 403.
- DNS gives my own devices a different answer than everyone else (per-client rewrites in AdGuard Home),
  which is what makes that identity check possible without breaking the TVs on the LAN.

## 4. Detection
`jt-guard` (systemd, runs every minute) pushes alerts to my phone and Mac for:
- failed single-sign-on logins
- a new device joining the tailnet
- SSH logins from unknown addresses
- a device probing 10+ closed ports
- a **canary file** being opened (a decoy "passwords" spreadsheet on the file share)

## 5. Recovery and supply chain
- Encrypted nightly backups with restic, with automatic integrity checks.
- Every container image **pinned by digest**, so nothing changes underneath me; updates are deliberate
  and re-pinned with a small tool.

## 6. Exposing one thing safely (Drop)
- Runs as its own Tailscale node with Funnel; the public port binds to 127.0.0.1 inside that node, so the
  internet can reach only it — not the reverse proxy, hub or other containers.
- Separate private API (owner-only through Caddy); returns 404 from outside.
- Rate limits per sender and overall, storage quotas, 15-minute expiry for unanswered offers, random
  128-bit tokens for links, strict CSP and download-only responses.
