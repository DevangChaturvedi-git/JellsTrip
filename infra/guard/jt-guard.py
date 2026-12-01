#!/usr/bin/env python3
"""JellsTrip guard: watches the server and sends alerts to Devang's phone and Mac through the hub.
Checks every minute: failed logins (Authelia), new tailnet devices, SSH logins from unknown places,
devices probing closed ports, and the tripwire file being opened."""
import json, subprocess, time, re, os, urllib.request
TO = ['phone-cvgho537xh', 'mac-ashell']
ST = '/var/lib/jt-guard.json'
KNOWN_SSH = ('192.168.1.50', '192.168.1.90', '192.168.1.200', '100.126.240.6', '100.94.243.46')
CANARY = '/mnt/data/Private/passwords.xlsx'
def sh(c): return subprocess.run(c, shell=True, capture_output=True, text=True, timeout=50).stdout
def load():
    try: return json.load(open(ST))
    except Exception: return {}
def alert(title, body):
    # the hub only takes messages from Devang's devices or from inside the server, so send from a container
    for to in TO:
        m = json.dumps({'to': to, 'from': 'server', 'fromName': 'JellsTrip guard', 'type': 'notify', 'title': title, 'body': body})
        r = subprocess.run(['pct', 'exec', '101', '--', 'docker', 'exec', '-i', 'homestack-proxy-1', 'curl', '-s', '-o', '/dev/null', '-w', '%{http_code}', '-m', '8',
                            '-H', 'Content-Type: application/json', '--data-binary', '@-', 'http://jellstrip-hub:8098/send'], input=m, capture_output=True, text=True, timeout=30)
        if r.stdout.strip() != '200': print('alert failed', to, r.stdout, r.stderr[:100], flush=True)
    print('ALERT', title, body, flush=True)
def once(s, k, every):  # don't repeat the same alert too often
    now = time.time(); w = s.setdefault('sent', {})
    if now - w.get(k, 0) < every: return False
    w[k] = now; return True
def tick(s):
    # 1) failed logins on the login page
    for l in sh("pct exec 101 -- docker logs --since 70s authelia 2>&1 | grep -i 'Unsuccessful'").splitlines():
        ip = (re.search(r'remote_ip=(\S+)', l) or [0, '?'])[1]; u = (re.search(r"by user '([^']*)'", l) or [0, ''])[1]
        if once(s, 'login' + ip, 600): alert('Failed login on your server', f"Someone at {ip} typed a wrong{' username' if not u else ' password for ' + u}.")
    # 2) new devices in the tailnet
    try: peers = json.loads(sh('tailscale status --json')).get('Peer', {})
    except Exception: peers = {}
    known = s.setdefault('peers', {})
    for k, p in peers.items():
        if k not in known:
            if known.get('_init'): alert('New device on your Tailscale', f"{p.get('HostName')} ({(p.get('TailscaleIPs') or ['?'])[0]}) just joined. If this isn't yours, remove it in Tailscale now.")
            known[k] = p.get('HostName')
    known['_init'] = 1
    # 3) SSH logins from anywhere unexpected (host + containers)
    for l in sh("journalctl -u ssh -u sshd --since -70s -o cat 2>/dev/null; pct exec 101 -- journalctl -u ssh --since -70s -o cat 2>/dev/null; pct exec 100 -- journalctl -u ssh --since -70s -o cat 2>/dev/null").splitlines():
        m = re.search(r'Accepted \S+ for (\S+) from (\S+)', l)
        if m and m.group(2) not in KNOWN_SSH: alert('SSH login on your server', f"{m.group(1)} logged in from {m.group(2)}.")
    # 4) a device knocking on many closed ports
    ports = {}
    for l in sh("journalctl -k --since -10min -o cat | grep JTDROP").splitlines():
        src = (re.search(r'SRC=(\S+)', l) or [0, ''])[1]; dpt = (re.search(r'DPT=(\d+)', l) or [0, ''])[1]
        if src.startswith(('192.168.', '100.')) and 'PROTO=TCP' in l: ports.setdefault(src, set()).add(dpt)   # udp is just casting/discovery chatter
    for src, ps in ports.items():
        if len(ps) >= 10 and once(s, 'scan' + src, 86400): alert('A device is probing your server', f"{src} tried {len(ps)} closed ports in 10 minutes. The firewall blocked it.")
    # 5) tripwire file opened
    st = sh(f"pct exec 101 -- stat -c '%X %Y' {CANARY} 2>/dev/null").split()
    if len(st) == 2:
        a, m = int(st[0]), int(st[1])
        if a > m:
            alert('Tripwire file was opened', f"Someone opened {CANARY.split('/mnt/data/')[1]} on the server (Samba or Files). If it wasn't you, something is inside your network.")
            sh(f"pct exec 101 -- touch -m {CANARY}")
s = load()
while True:
    try: tick(s); json.dump(s, open(ST, 'w'))
    except Exception as e: print('guard error', e, flush=True)
    time.sleep(60)
