#!/usr/bin/env python3
"""Pin every compose image to the exact version that is running now (image@sha256:...).
Run again after an update you chose, to pin the new versions: python3 /opt/homestack/tools/jt-pin.py"""
import subprocess, re, json, os, shutil, time
D='/opt/homestack'
f=next(p for p in ('docker-compose.yml','docker-compose.yaml','compose.yml','compose.yaml') if os.path.exists(os.path.join(D,p)))
F=os.path.join(D,f); src=open(F).read()
def sh(c): return subprocess.run(c,shell=True,capture_output=True,text=True).stdout.strip()
# what each running container actually uses
run={}
for line in sh("docker ps --format '{{.Image}}|{{.ID}}'").splitlines():
    img,cid=line.split('|'); iid=sh(f"docker inspect -f '{{{{.Image}}}}' {cid}")
    digs=json.loads(sh(f"docker image inspect -f '{{{{json .RepoDigests}}}}' {iid}") or '[]')
    if digs: run[img]=digs[0].split('@')[1]
out=[]; pinned=0; skipped=[]
for l in src.split('\n'):
    m=re.match(r'^(\s*image:\s*)(["\']?)([^"\'\s#@]+)\2(\s*(#.*)?)$', l)
    if m:
        ref=m.group(3); name=ref if ':' in ref.split('/')[-1] else ref+':latest'
        dg=run.get(ref) or run.get(name)
        if dg: l=f"{m.group(1)}{ref}@{dg}   # pinned {time.strftime('%Y-%m-%d')}"; pinned+=1
        else: skipped.append(ref)
    out.append(l)
new='\n'.join(out)
if new!=src:
    shutil.copy(F,F+'.bak-pin'); open(F,'w').write(new)
ok=subprocess.run(f"cd {D} && docker compose -f {f} config -q",shell=True,capture_output=True,text=True)
if ok.returncode!=0:
    shutil.copy(F+'.bak-pin',F); print('INVALID, restored:',ok.stderr[:300])
else: print(f'pinned {pinned} images in {f}; not running so not pinned: {len(skipped)}', ' '.join(skipped[:12]))
