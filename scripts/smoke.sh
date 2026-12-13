#!/usr/bin/env bash
set -euo pipefail
base=${BASE_URL:-http://127.0.0.1:8080}
python3 - "$base" "${EXPECT_FAULT:-false}" <<'PYTHON'
import json,sys,urllib.request,urllib.error
base,fault=sys.argv[1:]
def call(path,expected,token=None):
 req=urllib.request.Request(base+path,headers={'Authorization':'Bearer '+token} if token else {})
 try:r=urllib.request.urlopen(req,timeout=5)
 except urllib.error.HTTPError as e:r=e
 data=r.read();assert r.code==expected,(path,r.code,data)
 assert r.headers.get('X-Sentinel-Version');assert r.headers.get('X-Request-ID')
 return json.loads(data)
assert call('/health',200)['status']=='ok'
call('/version',200)
for route in ['users','products','orders']:
 code=502 if fault=='true' and route!='users' else 200
 body=call('/'+route,code)
 if code==200:assert body['service']==route
call('/usersXYZ',404);call('/missing',404);call('/admin/status',401,'invalid')
print('Smoke passed, fault='+fault)
PYTHON
