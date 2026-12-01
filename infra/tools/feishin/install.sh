#!/bin/bash
# Feishin web player at https://player.adi.arpa, locked to this server and talking to
# Octo (Subsonic mode) so streamed songs, mixed playlists and lyrics all work.
set -e
mkdir -p /opt/homestack/feishin
cat > /opt/homestack/feishin/docker-compose.yml <<'YML'
services:
  feishin:
    image: ghcr.io/jeffvli/feishin:latest
    container_name: feishin
    restart: unless-stopped
    ports:
      - "9180:9180"
    environment:
      SERVER_NAME: "JellsTrip"
      SERVER_TYPE: "subsonic"
      SERVER_URL: "https://player.adi.arpa"
      SERVER_LOCK: "true"
      ANALYTICS_DISABLED: "true"
YML
cd /opt/homestack/feishin && docker compose up -d

cd /opt/homestack
if ! grep -q "^player.adi.arpa" Caddyfile; then
  cp Caddyfile Caddyfile.bak-feishin
  # Appended in place (same file, same inode) so the bind mount keeps seeing it.
  cat >> Caddyfile <<'CADDY'

player.adi.arpa {
    tls internal
    # Same address serves the player and the music API, so the browser needs no
    # cross-site permission to reach it.
    handle /rest/* {
        reverse_proxy 192.168.1.90:5274
    }
    handle {
        reverse_proxy 192.168.1.90:9180
    }
}
CADDY
  if docker exec homestack-proxy-1 caddy validate --config /etc/caddy/Caddyfile >/dev/null 2>&1; then
    docker exec homestack-proxy-1 caddy reload --config /etc/caddy/Caddyfile
    echo "Caddy reloaded."
  else
    echo "Caddy rejected the new block; restoring the old file."
    cat Caddyfile.bak-feishin > Caddyfile
    docker exec homestack-proxy-1 caddy validate --config /etc/caddy/Caddyfile 2>&1 | tail -5
    exit 1
  fi
fi
sleep 4
echo "--- checks"
docker ps --filter name=feishin --format "{{.Names}} {{.Status}}"
curl -sk -o /dev/null -w "player page: %{http_code}\n" --resolve player.adi.arpa:443:192.168.1.90 https://player.adi.arpa/
curl -sk -o /dev/null -w "music API:   %{http_code}\n" --resolve player.adi.arpa:443:192.168.1.90 "https://player.adi.arpa/rest/ping.view?f=json"
echo "Open https://player.adi.arpa"
