#!/bin/bash
# 1) Moves Synapse's media to the big data drive.  2) Sets up a nightly Matrix backup.
# Run inside the Docker LXC (101). Safe to re-run.
set -e
cd /opt/homestack
SRC=matrix/synapse-data/media_store
DST=/mnt/data/matrix-media
VOL="- $DST:/data/media_store"

if grep -qF -- "$VOL" docker-compose.yml; then
  echo "== media is already on /mnt/data; skipping the move"
else
  mkdir -p "$DST"
  if command -v rsync >/dev/null; then
    echo "== 1. copying media while Synapse keeps running (this is the slow part)"
    rsync -a "$SRC"/ "$DST"/
  fi
  echo "== 2. stopping Synapse and the bridge for the final sync"
  docker stop mautrix-whatsapp matrix-synapse >/dev/null
  restore(){ docker start matrix-synapse mautrix-whatsapp >/dev/null; }
  if command -v rsync >/dev/null; then rsync -a --delete "$SRC"/ "$DST"/; else cp -au "$SRC"/. "$DST"/; fi
  chown -R 991:991 "$DST"
  A=$(find "$SRC" -type f | wc -l); B=$(find "$DST" -type f | wc -l)
  echo "   files: $A on the old disk, $B on the new one"
  if [ "$A" != "$B" ]; then echo "   MISMATCH - nothing changed, restarting as before"; restore; exit 1; fi

  echo "== 3. pointing Synapse at the new location"
  cp docker-compose.yml docker-compose.yml.bak-media
  sed -i "s#^\(\s*\)- /opt/homestack/matrix/synapse-data:/data\s*\$#&\n\1$VOL#" docker-compose.yml
  if ! grep -qF -- "$VOL" docker-compose.yml; then
    echo "   could not edit docker-compose.yml - nothing changed, restarting as before"
    cp docker-compose.yml.bak-media docker-compose.yml; restore; exit 1
  fi
  mv "$SRC" "$SRC.old"; mkdir "$SRC"; chown 991:991 "$SRC"
  docker compose up -d matrix-synapse >/dev/null 2>&1
  echo "   waiting for Synapse..."
  for i in $(seq 1 30); do curl -sf -m 2 http://localhost:8008/_matrix/client/versions >/dev/null && break; sleep 2; done
  docker start mautrix-whatsapp >/dev/null
  C=$(docker exec matrix-synapse sh -c 'find /data/media_store -type f | wc -l')
  echo "   Synapse sees $C media files at the new location"
  [ "$C" = "$A" ] && echo "   OK - old copy kept at $SRC.old until you delete it" || echo "   WARNING: count differs - tell Claude before deleting anything"
fi

echo "== 4. installing the nightly backup"
cat > /usr/local/bin/matrix-backup <<'EOF'
#!/bin/bash
# Nightly Matrix backup: both databases plus configs and keys. Keeps 7 days.
set -e
OUT=/mnt/data/backups/matrix; D=$(date +%F)
mkdir -p "$OUT/$D"; chmod 700 "$OUT"
for db in synapse mautrix_whatsapp; do
  docker exec matrix-postgres pg_dump -U synapse -Fc "$db" > "$OUT/$D/$db.dump.tmp"
  mv "$OUT/$D/$db.dump.tmp" "$OUT/$D/$db.dump"
done
cd /opt/homestack
tar czf "$OUT/$D/config.tgz" --ignore-failed-read \
  matrix/synapse-data/homeserver.yaml matrix/synapse-data/appservices \
  $(ls matrix/synapse-data/*.signing.key matrix/synapse-data/*.log.config 2>/dev/null) \
  mautrix-whatsapp/data/config.yaml mautrix-whatsapp/data/registration.yaml \
  docker-compose.yml .env 2>/dev/null || true
find "$OUT" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} +
echo "$(date '+%F %T') backup ok: $(du -sh "$OUT/$D" | cut -f1)" >> /var/log/matrix-backup.log
EOF
chmod +x /usr/local/bin/matrix-backup
cat > /etc/systemd/system/matrix-backup.service <<'EOF'
[Unit]
Description=Nightly Matrix backup
After=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/matrix-backup
EOF
cat > /etc/systemd/system/matrix-backup.timer <<'EOF'
[Unit]
Description=Nightly Matrix backup

[Timer]
OnCalendar=*-*-* 03:30:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload; systemctl enable --now matrix-backup.timer >/dev/null 2>&1

echo "== 5. first backup now"
/usr/local/bin/matrix-backup
ls -lh /mnt/data/backups/matrix/$(date +%F)/
echo "== disks now:"; df -h / /mnt/data | sed 1d
