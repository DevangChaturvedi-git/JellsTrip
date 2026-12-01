<div align="center">

# JellsTrip

### A self-hosted cloud for one person — and the apps I built on top of it

One budget desktop running **Proxmox VE** replaces almost every cloud service I used to rely on:
video, music, photos, files, Git, messaging, search, contacts and an AI orchestrator.
**~70 containers**, reachable from anywhere over **Tailscale**, with nothing open to the internet
except one purpose-built page.

![Proxmox](https://img.shields.io/badge/Proxmox_VE-E57000?style=flat-square&logo=proxmox&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-~70_containers-2496ED?style=flat-square&logo=docker&logoColor=white)
![Tailscale](https://img.shields.io/badge/Tailscale-zero--trust-242424?style=flat-square&logo=tailscale&logoColor=white)
![Caddy](https://img.shields.io/badge/Caddy-internal_TLS-1F88C0?style=flat-square&logo=caddy&logoColor=white)
![AdGuard](https://img.shields.io/badge/AdGuard_Home-+_Unbound-68BC71?style=flat-square&logo=adguard&logoColor=white)
![Android](https://img.shields.io/badge/Android-own_apps-3DDC84?style=flat-square&logo=android&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-own_shell-000000?style=flat-square&logo=apple&logoColor=white)

[Architecture](#architecture) · [My apps](#the-apps-i-built) · [Services](#services) · [Networking](#networking) · [Security](#security) · [Operations](#operations) · [Roadmap](#roadmap)

</div>

---

## Architecture

```mermaid
flowchart LR
  subgraph Devices["My devices"]
    Mac["MacBook<br/>a@ shell · JellsTrip for Mac"]
    Phone["Android phone<br/>JellsTrip · adi@yt"]
    TV["Android TVs<br/>adi@tv"]
  end
  Internet((Internet)) -- "Funnel: one page only" --> Drop
  Devices -- "Tailscale (WireGuard)" --> Caddy
  subgraph Host["Proxmox VE host"]
    subgraph CT100["CT100 · dns"]
      AG["AdGuard Home"] --> UB["Unbound (recursive)"]
      SR["Subnet router + exit node"]
    end
    subgraph CT101["CT101 · docker (~70 containers)"]
      Caddy["Caddy + Authelia SSO"] --> Media["Media"]
      Caddy --> Cloud["Personal cloud"]
      Caddy --> Hub["JellsTrip hub"]
      Caddy --> AI["Peanut + MCP servers"]
      Drop["Drop (isolated Tailscale node)"]
    end
    CT102["CT102 · print server"]
  end
```

| Proxmox container | Role |
|---|---|
| **CT100 `dns`** | AdGuard Home (filtering, per-client DNS) · Unbound upstream · Tailscale subnet router for the LAN and exit node |
| **CT101 `docker`** | ~70 containers behind Caddy (internal TLS, `*.adi.arpa` names) and Authelia SSO |
| **CT102 `print-server`** | CUPS printer sharing |

---

## The apps I built

Everything here runs on JellsTrip. These are my own code, not off-the-shelf services.

### 📺 adi@yt — YouTube and YouTube Music in one, on my own server → [adi-yt](https://github.com/DevangChaturvedi-git/adi-yt)
*"YouTube if Apple made it":* soft, frosted, Apple-style UI crossed with a terminal look
(`adi@yt:~/videos$`, green `/adi/feed` paths).
- **Web** (Mac browser), **native Android app** and **Android TV** — one account, so history, likes and
  *continue watching* follow me across devices.
- Switches between a full **video mode** and a full **music mode**: video comes from my Invidious instance,
  music from Navidrome plus Octorr (below), with liked songs, queue and search in one place.
- Sensible defaults set once (sponsor segments skipped, Shorts on their own page that can be turned off).
- **Play on…** any TV or my Mac through JellsTrip Connect; the phone becomes the remote.
- Friends can register from the app, but only get in after I approve them.

### 📡 adi@tv — the TV side → [adi-yt/tv](https://github.com/DevangChaturvedi-git/adi-yt/tree/main/tv)
- A **native Android TV app** that installs on any TV in the house without Tailscale.
- The **hall TV home screen**: a cinematic, 60 fps launcher (apps first, then live TV and music), dark only,
  with a button that stops apps running in the background.
- **Live TV** from the iptv-org India playlist with an EPG, grouped into news, sports, entertainment,
  music, movies and kids, most-watched first.
- Family members get media only (adi@tv and Jellyfin) through a separate guest account; TVs are debloated and run my [cleanyourtv fork](https://github.com/DevangChaturvedi-git/cleanyourtv) launcher.

### 🔗 JellsTrip Connect — an Apple-style ecosystem without Apple → [jellstrip-apps](https://github.com/DevangChaturvedi-git/jellstrip-apps)
- **Hub** (Python) that links my phone, Mac and TVs: presence, control, sharing, notifications.
- **JellsTrip for Android:** phone notifications on the Mac (with reply), answer/decline calls from the Mac
  keyboard, universal clipboard, find/ring, hotspot, battery, AirPods handoff, Quick Settings tiles,
  share-sheet targets, app updates pushed from the server.
- **JellsTrip for Mac:** menu-bar app with my devices, what they're playing and quick controls.
- **Drop:** AirDrop for anyone — people outside my server open a page and send me files; I accept or
  decline on my Mac or phone. Plus expiring share links.

### ⌨️ a@ — my macOS shell → [jellstrip-apps/mac-shell](https://github.com/DevangChaturvedi-git/jellstrip-apps/tree/main/mac-shell)
A Swift/SwiftUI shell that makes macOS feel like a tiling Linux desktop: sketchybar status bar, AeroSpace
tiling, a **⌘K palette** (apps, files, calculator, units, currency, time zones, emoji, clipboard, menu
items, snippets, quicklinks, phone controls), a notification centre for mirrored phone notifications,
and Wi-Fi / Bluetooth / sound panels.

### 🎵 Octorr — stream any song, own nothing extra → [octorr](https://github.com/DevangChaturvedi-git/octorr)
A customised Octo-Fiesta backend for Navidrome: songs that aren't in my library stream instantly through
my own Invidious, so playlists can mix owned and streamed tracks in any Subsonic client.

### 🔎 adi@search
A private search engine (SearXNG backend, my own front end) at `search.adi.arpa`, the default search on my
Mac and in the ⌘K palette.

### 🥜 Peanut → [Peanut](https://github.com/DevangChaturvedi-git/Peanut)
A self-hosted AI control plane: deterministic capability and model routing, a policy engine and approval
gate in front of every action, reaching my services through a dozen MCP servers.

### 💬 Matrix with a WhatsApp bridge
Synapse + mautrix-whatsapp so chats and history live on my server and I use Element X; bridged media is
kept for 30 days, and anything worth keeping is saved to Immich.

---

## Services

| Area | Running |
|---|---|
| **Video & TV** | Jellyfin (custom adi@yt theme, self-hosted, no CDN) · Jellyseerr · Invidious + companion · Threadfin |
| **Music** | Navidrome · Octorr · Lidarr · slskd · beets |
| **Photos & files** | Immich · FileBrowser · Samba · Syncthing |
| **Personal cloud** | Forgejo (Git) · Vaultwarden · Radicale (contacts & calendar) · Stalwart + SnappyMail (in progress) |
| **Messaging** | Matrix Synapse · mautrix-whatsapp |
| **Search** | SearXNG · adi@search |
| **AI** | Peanut · OmniRoute LLM gateway · MCP servers (homelab, network, workspace, memory, GitHub, Jellyfin, Navidrome, *arr, Jellyseerr, slskd, SearXNG, Obsidian) |
| **Acquisition** | Radarr · Sonarr · Lidarr · Prowlarr · qBittorrent |
| **Networking** | Caddy · Authelia · AdGuard Home · Unbound · Tailscale · WireGuard (wg-easy) |
| **Ops** | Portainer · Grafana · Prometheus · node-exporter · Telegraf · Homepage |

---

## Networking

- **Names, not ports:** Caddy serves every app as `name.adi.arpa` with its own internal certificate authority.
- **One login:** Authelia single sign-on in front of the web apps.
- **Private DNS:** AdGuard Home filters for every device; Unbound resolves recursively, so no upstream
  resolver sees my queries. Per-client rewrites send my own devices straight to the server over Tailscale.
- **Tailscale everywhere:** subnet router for the home LAN, exit node with automatic fallback on the Mac,
  limited shares for friends, and **Funnel for exactly one public page** (Drop), on its own isolated node.

## Security

The full write-up is in [docs/security.md](docs/security.md). In short:

| Step | What I did |
|---|---|
| **Audit** | Mapped all 68 containers: 41 published ports on every interface, 13 sites had no login in front, docker.sock was mounted in 4 containers, 12 secrets sat in the compose file |
| **Firewalls** | iptables chains on the host and both containers; **observe-only first, then enforced with a 4-minute auto-rollback**; persisted by systemd |
| **Identity-based access** | 27 sensitive sites accept only my devices (Tailscale identity at the reverse proxy); everyone else gets 403 |
| **Detection** | `jt-guard` alerts my phone and Mac on failed logins, new tailnet devices, unknown SSH, port scans and a **canary file** |
| **Recovery** | restic encrypted nightly backups with integrity checks |
| **Supply chain** | every image **pinned by digest**; updates are deliberate and re-pinned |

## Operations

- **Infrastructure as code:** one `docker-compose.yml` for the stack; secrets in `.env`, never in Git.
- **Builds on the server:** Android apps build in Docker and ship to my phone through the hub.
- **Self-healing:** a watchdog runs every 2 minutes and after boot — it restarts containers that died in a power cut, recreates ones that lost their published ports, and leaves the ones I stopped on purpose alone (home has several power cuts a day).
- **Monitoring:** Prometheus + node-exporter + Telegraf into Grafana; alerts go to my phone.

## In this repo

| Path | What |
|---|---|
| `docker-compose.yml` | The stack (secrets replaced with `CHANGEME`) |
| `infra/caddy/` | Reverse proxy, owner-only access, per-site rules |
| `infra/firewall/` | Host / CT100 / CT101 firewall scripts and the safe-apply wrapper |
| `infra/guard/` | `jt-guard` intrusion alerting |
| `infra/backup/` | Encrypted restic backup |
| `infra/tools/` | Image pinning, plus small tools: WhatsApp media → Immich export (`wa-immich`), Matrix migration, WhatsApp status auto-cleanup, music tag fixer, Feishin auto-login |
| `infra/resilience/` | Self-healing watchdog: Docker waits for Tailscale at boot, crashed containers restart, containers that lost their ports are recreated (rate-limited) |
| `infra/drop/` | Drop's compose and Funnel config |
| `docs/` | Design notes and the security write-up |

## Roadmap

- [ ] Own mail: Stalwart at home, an **Oracle Cloud** VM as the incoming front door over Tailscale
- [ ] Private location history and a money tracker from bank/UPI SMS
- [ ] Off-site encrypted backups, CrowdSec, passkeys on the login page
- [ ] Wear OS watch app; adi@ phone launcher

<div align="center"><sub>Built and run by <a href="https://github.com/DevangChaturvedi-git">Devang Chaturvedi</a></sub></div>
