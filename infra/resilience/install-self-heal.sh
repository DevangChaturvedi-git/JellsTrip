#!/bin/bash
# Makes the homestack survive reboots on its own. Run inside the Docker LXC (101).
set -e

echo "== 1. let Docker bind the Tailscale address even before Tailscale is up"
echo 'net.ipv4.ip_nonlocal_bind = 1' > /etc/sysctl.d/99-nonlocal-bind.conf
sysctl -q -p /etc/sysctl.d/99-nonlocal-bind.conf && echo "   ok" || echo "   WARN: sysctl not permitted here (the watchdog below still covers it)"

echo "== 2. make Docker wait for Tailscale at boot"
if systemctl list-unit-files 2>/dev/null | grep -q '^tailscaled.service'; then
  mkdir -p /etc/systemd/system/docker.service.d
  cat > /etc/systemd/system/docker.service.d/wait-tailscale.conf <<'EOF'
[Unit]
After=tailscaled.service network-online.target
Wants=tailscaled.service network-online.target

[Service]
ExecStartPre=/bin/bash -c 'for i in $(seq 1 45); do tailscale ip -4 >/dev/null 2>&1 && exit 0; sleep 2; done; exit 0'
EOF
  echo "   ok"
else
  echo "   tailscaled is not a service here; skipped"
fi

echo "== 3. install the self-healing watchdog"
cat > /usr/local/bin/homestack-heal <<'EOF'
#!/bin/bash
# Self-heal for the Docker stack. Runs every 2 minutes and shortly after boot.
#  - starts containers that died in a crash/reboot or never started
#  - recreates containers that are "running" but lost their published ports
# Containers you stopped yourself (clean exit) are left alone.
LOG=/var/log/homestack-heal.log
STATE=/run/homestack-heal; mkdir -p "$STATE"
IGNORE=" dab-downloader "
log(){ echo "$(date '+%F %T') $*" >> "$LOG"; }

# No more than 5 attempts per container per hour, so a truly broken one is not hammered.
allowed(){
  local f="$STATE/$1" now; now=$(date +%s)
  touch "$f"
  [ -s "$f" ] && awk -v n="$now" '$1 > n-3600' "$f" > "$f.t" && mv "$f.t" "$f"
  [ "$(wc -l < "$f")" -ge 5 ] && return 1
  echo "$now" >> "$f"
}

docker info >/dev/null 2>&1 || exit 0

for c in $(docker ps -a --filter status=exited --filter status=created --filter status=dead --format '{{.Names}}' | sort -u); do
  case "$IGNORE" in *" $c "*) continue;; esac
  [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = "true" ] && continue
  code=$(docker inspect -f '{{.State.ExitCode}}' "$c" 2>/dev/null)
  policy=$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "$c" 2>/dev/null)
  status=$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null)
  [ "$policy" = "no" ] && continue                       # one-shot jobs
  if [ "$status" = "exited" ]; then
    case "$code" in 0|137|143) continue;; esac           # stopped on purpose
  fi
  allowed "$c" || { log "giving up on $c for now (5 tries/hour)"; continue; }
  log "starting $c (was $status, exit $code)"
  docker start "$c" >> "$LOG" 2>&1
done

for c in $(docker ps --format '{{.Names}}'); do
  want=$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$c" 2>/dev/null)
  mode=$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$c" 2>/dev/null)
  have=$(docker inspect -f '{{range $p,$b := .NetworkSettings.Ports}}{{if $b}}x{{end}}{{end}}' "$c" 2>/dev/null)
  [ "${want:-0}" -gt 0 ] || continue
  [ "$mode" = "host" ] && continue
  case "$mode" in container:*) continue;; esac
  [ -n "$have" ] && continue
  svc=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' "$c")
  wd=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$c")
  [ -n "$svc" ] && [ -d "$wd" ] || continue
  allowed "$c" || { log "giving up on $c for now (5 tries/hour)"; continue; }
  log "recreating $c ($svc): running but no published ports"
  (cd "$wd" && docker compose up -d --force-recreate "$svc") >> "$LOG" 2>&1
done
EOF
chmod +x /usr/local/bin/homestack-heal

cat > /etc/systemd/system/homestack-heal.service <<'EOF'
[Unit]
Description=Self-heal the homestack containers
After=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/homestack-heal
EOF
cat > /etc/systemd/system/homestack-heal.timer <<'EOF'
[Unit]
Description=Run homestack self-heal every 2 minutes

[Timer]
OnBootSec=90
OnUnitActiveSec=120

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now homestack-heal.timer >/dev/null 2>&1
echo "   ok"

echo "== 4. heal right now"
/usr/local/bin/homestack-heal; sleep 6
tail -n 8 /var/log/homestack-heal.log 2>/dev/null || echo "   nothing needed healing"
echo "== 5. still not running:"
docker ps -a --filter status=exited --filter status=restarting --filter status=created --format '   {{.Names}}  {{.Status}}'
echo "== proxy: $(docker ps --filter name=proxy-1 --format '{{.Status}} | {{.Ports}}' | cut -c1-160)"
