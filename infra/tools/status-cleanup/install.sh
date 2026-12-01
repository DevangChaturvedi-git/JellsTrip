#!/bin/bash
# Auto-delete WhatsApp status photos/videos older than 7 days. Run inside the Docker LXC (101).
set -e
TOKFILE=/root/.homestack-admin-token

if [ ! -s "$TOKFILE" ]; then
  echo "== creating a dedicated admin account for maintenance jobs"
  PW=$(head -c 32 /dev/urandom | base64 | tr -dc A-Za-z0-9)
  docker exec matrix-synapse register_new_matrix_user -c /data/homeserver.yaml -a -u homestack-admin -p "$PW" http://localhost:8008 >/dev/null 2>&1 || true
  TOKEN=$(curl -s -X POST http://localhost:8008/_matrix/client/v3/login -H 'Content-Type: application/json' \
    -d "{\"type\":\"m.login.password\",\"identifier\":{\"type\":\"m.id.user\",\"user\":\"homestack-admin\"},\"password\":\"$PW\",\"initial_device_display_name\":\"maintenance jobs\"}" \
    | grep -o '"access_token":"[^"]*"' | cut -d'"' -f4)
  [ -n "$TOKEN" ] || { echo "could not create the admin account"; exit 1; }
  umask 077; echo "$TOKEN" > "$TOKFILE"
fi

cat > /usr/local/bin/wa-status-cleanup <<'EOF'
#!/bin/bash
# Deletes WhatsApp status messages and their media once they are older than KEEP_DAYS.
KEEP_DAYS=${KEEP_DAYS:-7}
LOG=/var/log/wa-status-cleanup.log
TOKEN=$(cat /root/.homestack-admin-token)
H="Authorization: Bearer $TOKEN"
API=http://localhost:8008
sql(){ docker exec matrix-postgres psql -U synapse -d "$1" -At -c "$2"; }

ROOM=$(sql mautrix_whatsapp "select mxid from portal where id like 'status%' and mxid is not null limit 1;")
[ -n "$ROOM" ] || ROOM=$(sql synapse "select room_id from room_stats_state where name='WhatsApp Status Broadcast' limit 1;")
[ -n "$ROOM" ] || { echo "$(date '+%F %T') no status room found" >> "$LOG"; exit 0; }
CUTOFF=$(( ($(date +%s) - KEEP_DAYS*86400) * 1000 ))

IDS=$(sql synapse "select distinct substring(u from 'mxc://matrix/(.+)') from (
    select ej.json::json->'content'->>'url' as u from events e join event_json ej on ej.event_id=e.event_id
      where e.room_id='$ROOM' and e.type='m.room.message' and e.origin_server_ts < $CUTOFF
    union
    select ej.json::json->'content'->'info'->>'thumbnail_url' from events e join event_json ej on ej.event_id=e.event_id
      where e.room_id='$ROOM' and e.type='m.room.message' and e.origin_server_ts < $CUTOFF
  ) x where u like 'mxc://matrix/%';")

n=0
for id in $IDS; do
  code=$(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$API/_synapse/admin/v1/media/matrix/$id" -H "$H")
  [ "$code" = "200" ] && n=$((n+1))
done

ENC=$(printf %s "$ROOM" | sed 's/!/%21/;s/:/%3A/')
curl -s -o /dev/null -X POST "$API/_synapse/admin/v1/purge_history/$ENC" -H "$H" -H 'Content-Type: application/json' \
  -d "{\"purge_up_to_ts\": $CUTOFF, \"delete_local_events\": true}"
echo "$(date '+%F %T') removed $n media files and status messages older than $KEEP_DAYS days" >> "$LOG"
EOF
chmod 700 /usr/local/bin/wa-status-cleanup

cat > /etc/systemd/system/wa-status-cleanup.service <<'EOF'
[Unit]
Description=Delete old WhatsApp statuses
After=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/wa-status-cleanup
EOF
cat > /etc/systemd/system/wa-status-cleanup.timer <<'EOF'
[Unit]
Description=Delete old WhatsApp statuses nightly

[Timer]
OnCalendar=*-*-* 04:15:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload; systemctl enable --now wa-status-cleanup.timer >/dev/null 2>&1

echo "== first run"
/usr/local/bin/wa-status-cleanup
tail -n 2 /var/log/wa-status-cleanup.log
echo "== statuses currently stored: $(docker exec matrix-postgres psql -U synapse -d synapse -At -c "select count(*) from events e join room_stats_state s on s.room_id=e.room_id where s.name='WhatsApp Status Broadcast' and e.type='m.room.message';")"
