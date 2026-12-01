#!/usr/bin/env python3
"""Copy WhatsApp photos/videos out of Synapse into a folder Immich imports.

Each file lands at /mnt/data/whatsapp-media/<Chat name>/<date>_<id>.<ext> with its
modification time set to the moment it was sent on WhatsApp, which is the date
Immich puts it on the timeline (WhatsApp strips EXIF). Incremental: remembers the
last event it exported, so the hourly run only copies what is new.
"""
import csv, io, json, os, re, shutil, subprocess, sys
from datetime import datetime, timezone

MEDIA = "/opt/homestack/matrix/synapse-data/media_store/local_content"
OUT = "/mnt/data/whatsapp-media"
STATE = os.path.join(OUT, ".last_stream_ordering")
EXT = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/gif": "gif",
       "video/mp4": "mp4", "video/3gpp": "3gp", "video/quicktime": "mov", "image/heic": "heic"}

os.makedirs(OUT, exist_ok=True)
last = int(open(STATE).read().strip()) if os.path.exists(STATE) else 0

sql = f"""
copy (
  select e.stream_ordering, e.origin_server_ts, coalesce(s.name, e.room_id), ej.json
  from events e
  join event_json ej on ej.event_id = e.event_id
  left join room_stats_state s on s.room_id = e.room_id
  where e.type = 'm.room.message'
    and e.stream_ordering > {last}
    and e.room_id in (select room_id from rooms where creator like '@whatsappbot%')
    and (ej.json::json->'content'->>'msgtype') in ('m.image', 'm.video')
  order by e.stream_ordering
) to stdout with csv
"""
out = subprocess.run(["docker", "exec", "-i", "matrix-postgres", "psql", "-qU", "synapse", "-d", "synapse"],
                     input=sql, capture_output=True, text=True, check=True).stdout

done = skipped = 0
newest = last
for so, ts, room, raw in csv.reader(io.StringIO(out)):
    newest = max(newest, int(so))
    c = json.loads(raw).get("content", {})
    url = c.get("url", "")
    if not url.startswith("mxc://"):
        skipped += 1; continue                 # encrypted or missing media
    mid = url.rsplit("/", 1)[-1]
    src = os.path.join(MEDIA, mid[:2], mid[2:4], mid[4:])
    if not os.path.exists(src):
        skipped += 1; continue                 # media never arrived (expired on WhatsApp)
    mime = (c.get("info") or {}).get("mimetype", "")
    ext = EXT.get(mime) or (os.path.splitext(c.get("body", ""))[1].lstrip(".") or "bin")
    when = datetime.fromtimestamp(int(ts) / 1000, tz=timezone.utc)
    chat = re.sub(r'[\\/:*?"<>|]+', "_", room.replace(" (WA)", "")).strip() or "Unknown"
    dst_dir = os.path.join(OUT, chat)
    os.makedirs(dst_dir, exist_ok=True)
    dst = os.path.join(dst_dir, f"{when:%Y-%m-%d_%H%M%S}_{mid[:8]}.{ext}")
    if not os.path.exists(dst):
        shutil.copy2(src, dst)
        os.utime(dst, (when.timestamp(), when.timestamp()))
        done += 1

with open(STATE, "w") as f:
    f.write(str(newest))
print(f"exported {done} new files, skipped {skipped}, up to stream {newest}")
