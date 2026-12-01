#!/bin/bash
# JellsTrip nightly backup: encrypted (restic) to the NVMe system drive, a different disk from your data.
set -uo pipefail
export RESTIC_REPOSITORY=/srv/backup/restic RESTIC_PASSWORD_FILE=/root/.restic-pass RESTIC_CACHE_DIR=/var/cache/restic
LOG=/srv/backup/last.log; ST=/srv/backup/status.json; T0=$(date +%s)
exec > >(tee $LOG) 2>&1
say(){ echo "[$(date '+%F %T')] $*"; }
fail(){ say "FAILED: $*"; printf '{"ok":false,"at":%s,"msg":"%s"}\n' "$(date +%s)" "$*" > $ST; exit 1; }
pct status 101 | grep -q running || fail "docker container not running"
say "database dumps"
pct exec 101 -- bash -c '
set -e; D=/opt/homestack/dbdumps; mkdir -p $D; chmod 700 $D
for c in invidious-db matrix-postgres immich_postgres; do
  u=$(docker exec $c printenv POSTGRES_USER 2>/dev/null || echo postgres)
  docker exec $c pg_dumpall -U "$u" | zstd -q -3 > $D/$c.sql.zst.tmp && mv $D/$c.sql.zst.tmp $D/$c.sql.zst
done
cp -a /opt/homestack/vaultwarden/data/db.sqlite3 $D/vaultwarden.sqlite3 2>/dev/null || true' || fail "database dump"
# each part is streamed out of its container as a tar and stored deduplicated + encrypted
part(){ name=$1; shift; say "backup $name"
  "$@" | restic backup --stdin --stdin-filename "$name.tar" --tag nightly --tag "$name" --quiet; local rc=("${PIPESTATUS[@]}")
  # tar exit 1 = some files changed while reading (live databases, logs): fine; 2+ = real failure
  [ "${rc[0]}" -le 1 ] && [ "${rc[1]}" -eq 0 ] || fail "backup $name (tar ${rc[0]}, restic ${rc[1]})"; }
part homestack pct exec 101 -- tar -C /opt/homestack --warning=no-file-changed --warning=no-file-ignored -cf - --exclude=./_trash --exclude=./immich-db --exclude='./matrix/postgres*' --exclude='./monitoring/prometheus*' --exclude='*.apk' --exclude='*.bak*' .
part appconfig pct exec 101 -- tar -C /mnt/data/config --warning=no-file-changed --warning=no-file-ignored -cf - --exclude='*/cache' --exclude='*/transcodes' --exclude='*/log' --exclude='*/logs' --exclude='./jellyfin/metadata/library' .
part adguard pct exec 100 -- tar -C /opt/AdGuardHome --warning=no-file-changed -cf - --exclude=./data/querylog.json --exclude=./data/stats.db .
say "backup host"
restic backup --tag nightly --tag host --quiet --exclude /root/.cache /etc /root /opt/network-mcp /opt/devang-ai || fail "backup host"
say "retention"
restic forget --tag nightly --group-by tags --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune --quiet || fail "prune"
if [ "$(date +%d)" = "01" ] || [ "${1:-}" = "--test" ]; then
  say "restore test"
  restic check --read-data-subset=10% || fail "check"
  restic dump latest --tag homestack /homestack.tar | tar -tf - ./Caddyfile >/dev/null && say "restore test ok (Caddyfile readable from backup)" || fail "restore test"
fi
SZ=$(du -sh /srv/backup/restic | cut -f1)
printf '{"ok":true,"at":%s,"secs":%s,"repo":"%s"}\n' "$(date +%s)" $(( $(date +%s)-T0 )) "$SZ" > $ST
say "done, repo $SZ"
