#!/usr/bin/env python3
"""Real binary stable/fault smoke plus SIGTERM cleanup without Docker."""
import os, subprocess, time, urllib.request, socket
from pathlib import Path
root=Path(__file__).resolve().parents[1]
processes=[]
def port():
 with socket.socket() as s:s.bind(('127.0.0.1',0));return s.getsockname()[1]
def start(binary,env):
 p=subprocess.Popen([str(root/'bin'/binary)],env={**os.environ,**env},stdout=subprocess.DEVNULL,stderr=subprocess.PIPE);processes.append(p);return p
def wait(base):
 for _ in range(100):
  try:
   with urllib.request.urlopen(base+'/health',timeout=.1) as r:
    if r.code==200:return
  except Exception:time.sleep(.05)
 raise RuntimeError('process did not become ready')
try:
 upstreams={}
 for name in ['users','products','orders']:
  n=port();start('mock',{'SERVICE_NAME':name,'PORT':str(n)});upstreams[name]=f'http://127.0.0.1:{n}';wait(upstreams[name])
 for fault in [False,True]:
  n=port();env={k.upper()+'_UPSTREAMS':v for k,v in upstreams.items()}
  if fault:
   for k in ['PRODUCTS_UPSTREAMS','ORDERS_UPSTREAMS']:env[k]='http://127.0.0.1:1'
  base=f'http://127.0.0.1:{n}';p=start('gateway',{**env,'PORT':str(n),'ADMIN_TOKEN':'local-integration-only','APP_VERSION':'fault' if fault else 'stable'})
  wait(base)
  subprocess.run([str(root/'bin/gateway'),'healthcheck'],env={**os.environ,'PORT':str(n)},check=True)
  with urllib.request.urlopen(base+'/version') as r:
   import json
   assert json.load(r)['version']==('fault' if fault else 'stable')
  subprocess.run(['bash',str(root/'scripts/smoke.sh')],env={**os.environ,'BASE_URL':base,'EXPECT_FAULT':str(fault).lower()},check=True)
  req=urllib.request.Request(base+'/admin/status',headers={'Authorization':'Bearer local-integration-only'})
  with urllib.request.urlopen(req) as r:assert r.code==200
  p.terminate();assert p.wait(timeout=25)==0
 print('Binary integration passed, including stable/fault and SIGTERM')
finally:
 for p in processes:
  if p.poll() is None:p.terminate()
 for p in processes:
  try:p.wait(timeout=25)
  except subprocess.TimeoutExpired:p.kill()
