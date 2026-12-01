#!/bin/bash
# Installs the WhatsApp -> Immich exporter on the Docker LXC and mounts its folder into Immich.
set -e
cd /opt/homestack
install -m 755 /tmp/wa-immich/wa-immich-export.py /usr/local/bin/wa-immich-export
mkdir -p /mnt/data/whatsapp-media

# Give Immich read-only access to the export folder (once).
if ! grep -q '/mnt/data/whatsapp-media' docker-compose.yml; then
  cp docker-compose.yml docker-compose.yml.bak-immich
  python3 - <<'PY'
import re
p = "docker-compose.yml"; s = open(p).read()
i = s.index("\n  immich-server:\n")
j = s.index("      - /etc/localtime:/etc/localtime:ro\n", i) + len("      - /etc/localtime:/etc/localtime:ro\n")
s = s[:j] + "      - /mnt/data/whatsapp-media:/mnt/whatsapp:ro\n" + s[j:]
open(p, "w").write(s)
PY
  docker compose up -d immich-server
fi

echo "15 * * * * root /usr/local/bin/wa-immich-export >> /var/log/wa-immich-export.log 2>&1" > /etc/cron.d/wa-immich-export
echo "== first export run"
/usr/local/bin/wa-immich-export
du -sh /mnt/data/whatsapp-media
