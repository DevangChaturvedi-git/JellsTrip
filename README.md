# JellsTrip — self-hosted home infrastructure

A budget desktop PC running **Proxmox VE** that replaces most of the cloud services I used to depend on:
media, photos, music, files, Git, messaging, search, contacts/calendar and a personal AI orchestrator —
about **70 containers**, reachable from anywhere over **Tailscale**; the only thing exposed to the internet is one small page (Drop) via Tailscale Funnel.

## Layout

| Proxmox container | Role |
|---|---|
| **CT100 `dns`** | AdGuard Home (filtering, per-client DNS rewrites) · Tailscale **subnet router** for the home LAN and **exit node** |
| **CT101 `docker`** | ~70 Docker containers behind Caddy · Unbound recursive resolver · Tailscale node |
| **CT102 `print-server`** | CUPS printer sharing |

```text
 Internet ──✗ (no port forwards)
                    Tailscale tailnet (WireGuard)
 Mac / phone ─────────────────────┐
                                   ▼
            ┌──────────── CT101 docker ─────────────┐
            │ Caddy (internal TLS, *.adi.arpa)       │
            │  ├─ Authelia SSO + owner-only sites    │
            │  └─ ~70 services (below)               │
            └────────────────────────────────────────┘
 CT100 dns: AdGuard Home → Unbound (recursive), subnet router + exit node
 Drop: one public page via Tailscale Funnel on its own isolated node
```

## Services (highlights)

- **Media:** Jellyfin, Navidrome (+ custom streaming backend), Immich, Invidious with my own adi@yt
  client (web, Android, TV), Jellyseerr and the *arr stack
- **Personal cloud:** Forgejo (Git), Vaultwarden, FileBrowser, Samba, Syncthing, Radicale
  (CalDAV/CardDAV), Stalwart mail (in progress), SearXNG (adi@search)
- **Messaging:** Matrix Synapse + WhatsApp bridge, with a 30-day media retention policy
- **AI:** [Peanut](https://github.com/DevangChaturvedi-git/peanut) orchestrator + a dozen MCP servers, OmniRoute LLM gateway
- **Devices:** the [JellsTrip Connect hub](https://github.com/DevangChaturvedi-git/jellstrip-apps)
  that links my phone, Mac and TVs
- **Ops:** Portainer, Grafana + Prometheus + node-exporter + Telegraf, Homepage dashboard

## Networking

- **Caddy** reverse proxy with internal TLS; every service gets a `*.adi.arpa` name instead of IP:port.
- **Authelia** single sign-on in front of the web apps.
- **AdGuard Home + Unbound:** network-wide filtering and recursive DNS (no upstream resolver sees my queries).
  Per-client rewrites send my own devices straight to the server over Tailscale, so the server knows which
  device is asking.
- **Tailscale:** subnet router, exit node with automatic fallback, limited sharing for friends, and Funnel
  for exactly one public page.

## Security hardening (Nov 2026)

1. **Audit** of 68 containers: 41 published ports on every interface, 13 sites had no login in front,
   docker.sock was mounted in 4 containers, and 12 secrets sat in the compose file.
2. **Host firewalls** (iptables) on the Proxmox host and both containers, written as segmented chains.
   Rolled out safely: **observe-only logging first, then enforce with a 4-minute automatic rollback**;
   kept across reboots by a systemd unit. Wi-Fi now only reaches the reverse proxy and a few media ports.
3. **Identity-based access:** 27 sites accept only my devices, identified by their Tailscale addresses at
   the reverse proxy; everyone else gets 403.
4. **Intrusion alerts** (`jt-guard`, systemd): failed logins, new tailnet devices, SSH from unknown IPs,
   port scans and a decoy **canary file** — pushed to my phone and Mac.
5. **Backups:** restic, encrypted, nightly, with integrity checks.
6. **Supply chain:** all images **pinned by digest**; a small tool re-pins after a deliberate update.

## In this repo

| Path | What |
|---|---|
| `docker-compose.yml` | The stack (secrets replaced with `CHANGEME`; real values live in `.env`) |
| `infra/caddy/Caddyfile` | Reverse proxy, owner-only snippet, per-site rules (secrets redacted) |
| `infra/firewall/` | Host / CT100 / CT101 firewall scripts and the safe-apply wrapper |
| `infra/guard/jt-guard.py` | Intrusion alerting service |
| `infra/backup/jt-backup.sh` | Encrypted restic backup |
| `infra/tools/jt-pin.py` | Pin compose images to digests |
| `infra/drop/` | Drop's compose + Tailscale Funnel config |
| `docs/` | Notes and the security write-up |

## Related

- [Peanut](https://github.com/DevangChaturvedi-git/peanut) — self-hosted personal AI control plane
- [jellstrip-apps](https://github.com/DevangChaturvedi-git/jellstrip-apps) — hub, Android/Mac apps, Drop
- [AURA](https://github.com/DevangChaturvedi-git/AURA) — distributed audio appliance on this network
