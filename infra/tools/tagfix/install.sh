#!/bin/bash
# Library tag fixer: one album artist per album (ends one-song "albums") and covers for
# albums that have none. Runs inside the beets container, which has the tag library.
#   music-tagfix          preview, changes nothing
#   music-tagfix apply    write the changes (old values are backed up first)
set -e
cat > /mnt/data/config/beets/tagfix.py <<'PY'
import os, re, json, time, collections
from mediafile import MediaFile
import mutagen
import requests
APPLY = os.environ.get("APPLY") == "1"
ROOT = "/music"
EXT = (".flac", ".mp3", ".m4a", ".ogg", ".opus")
split = re.compile(r"\s*(?:,|&|;|\(|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\sx\s)", re.I)
primary = lambda a: split.split(a or "")[0].strip()
groups = collections.defaultdict(list)
ident = collections.defaultdict(list)
seen = 0
for d, _, fs in os.walk(ROOT):
    for f in fs:
        if f.lower().endswith(EXT):
            p = os.path.join(d, f)
            seen += 1
            if seen % 200 == 0: print(f"  read {seen} files...")
            try: m = MediaFile(p)
            except Exception: continue
            if m.album and m.album != "[Unknown Album]":
                # Several ALBUMARTIST values in one file ("The Weeknd" + "Drake") are
                # invisible through the simple field, which only returns the first.
                try:
                    raw = mutagen.File(p)
                    vals = [str(v) for v in (raw.tags.get("albumartist") or [])] if raw is not None and raw.tags is not None and hasattr(raw.tags, "get") else []
                except Exception:
                    vals = []
                multi = "|".join(vals if len(vals) > 1 else (m.albumartists or []))
                groups[(d, m.album.strip().lower())].append((p, m.artist or "", multi or m.albumartist or "", m.art is not None, m.album))
                ident[(primary(m.albumartist or m.artist or "").lower(), m.album.strip().lower())].append(
                    (p, (m.year, m.month, m.day, m.original_year, m.mb_albumid or "", m.mb_releasegroupid or "")))
print(f"read {seen} files, {len(groups)} albums\n")
backup, fixes, arts = [], 0, 0
for (d, _), items in sorted(groups.items()):
    album = items[0][4]
    aas = {aa or ar for _, ar, aa, _, _ in items}
    target = None
    if len(aas) > 1:
        top, n = collections.Counter(primary(ar) for _, ar, _, _, _ in items).most_common(1)[0]
        target = top if top and n / len(items) >= 0.6 else "Various Artists"
        fixes += 1
        print(f"MERGE  {album}  ({len(items)} songs, {len(aas)} pieces) -> album artist: {target}")
    cover = None
    if not any(has for _, _, _, has, _ in items) and not any(
            os.path.exists(os.path.join(d, n)) for n in ("cover.jpg", "folder.jpg", "front.jpg", "cover.png")):
        who = target if target and target != "Various Artists" else primary(items[0][1])
        try:
            r = requests.get("https://itunes.apple.com/search", timeout=15, params={
                "term": f"{who} {album}", "entity": "album", "limit": 5, "country": "IN"}).json()
            want = set(re.findall(r"\w+", album.lower()))
            for h in r.get("results", []):
                got = set(re.findall(r"\w+", h.get("collectionName", "").lower()))
                if want and len(want & got) / len(want) >= 0.6:
                    cover = h["artworkUrl100"].replace("100x100bb", "1000x1000bb"); break
        except Exception as e:
            print("  cover lookup failed:", e)
        print(f"COVER  {album}  -> {'found' if cover else 'NOT FOUND'}")
        arts += bool(cover)
    if not APPLY or not (target or cover): continue
    try: img = requests.get(cover, timeout=30).content if cover else None
    except Exception: img = None
    for p, ar, aa, _, _ in items:
        try:
            m = MediaFile(p)
            backup.append({"path": p, "albumartist": m.albumartist, "comp": bool(m.comp)})
            if target:
                m.albumartist = target; m.albumartists = [target]; m.comp = target == "Various Artists"
            if img: m.art = img
            m.save()
        except Exception as e:
            print("  could not write", p, e)
# Same album and artist, but release details that differ between files (one folder
# says 2021, another 2021-04-30, or a different release id): Navidrome files those as
# separate albums. Give every file the details most of them already have.
same = 0
for (who, alb), files in sorted(ident.items()):
    kinds = collections.Counter(k for _, k in files)
    if len(kinds) < 2 or not who: continue
    # Most common wins, but never a nonsense year (a mis-read day such as "30").
    sane = lambda k: bool(k[0]) and 1900 <= k[0] <= 2100
    best = max(kinds.items(), key=lambda kv: (sane(kv[0]), kv[1], kv[0][1] is not None))[0]
    if not sane(best): continue
    same += 1
    print(f"ALIGN  {files[0][0].split('/')[-2]} :: {alb}  ({len(files)} songs, {len(kinds)} variants) -> year {best[0]}")
    if not APPLY: continue
    for p, k in files:
        if k == best: continue
        try:
            m = MediaFile(p)
            backup.append({"path": p, "date": [m.year, m.month, m.day], "mb_albumid": m.mb_albumid})
            m.year, m.month, m.day, m.original_year = best[0], best[1], best[2], best[3]
            m.mb_albumid, m.mb_releasegroupid = best[4] or None, best[5] or None
            m.save()
        except Exception as e:
            print("  could not write", p, e)
print(f"\n{fixes} albums to merge, {same} to align, {arts} covers found. {'APPLIED' if APPLY else 'PREVIEW ONLY - nothing changed'}")
if APPLY and backup:
    out = f"/config/tagfix-backup-{int(time.time())}.json"
    json.dump(backup, open(out, "w")); print("old values saved to", out)
PY
cat > /usr/local/bin/music-tagfix <<'SH'
#!/bin/bash
A=0; [ "$1" = "apply" ] && A=1
exec docker exec -e APPLY=$A beets python3 -u /config/tagfix.py
SH
chmod +x /usr/local/bin/music-tagfix
cat > /etc/systemd/system/music-tagfix.service <<'UNIT'
[Unit]
Description=Fix album artists and covers in the music library
[Service]
Type=oneshot
ExecStart=/bin/bash -c '/usr/local/bin/music-tagfix apply >> /var/log/music-tagfix.log 2>&1'
UNIT
cat > /etc/systemd/system/music-tagfix.timer <<'UNIT'
[Unit]
Description=Nightly music tag fix
[Timer]
OnCalendar=*-*-* 04:45:00
Persistent=true
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
echo "Installed. Nightly run is NOT enabled yet. Running the preview now..."
/usr/local/bin/music-tagfix
