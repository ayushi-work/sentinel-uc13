#!/usr/bin/env python3
"""Build isolated Compose releases and verify stable, fault and restored behavior."""
import json
import os
from pathlib import Path
import subprocess
import urllib.request
import urllib.error

root = Path(__file__).resolve().parents[1]
sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
project = os.environ.get('COMPOSE_PROJECT_NAME', 'sentinel-validation')
platform = os.environ.get('SENTINEL_TEST_PLATFORM', '')
if platform and platform not in ('linux/arm64', 'linux/amd64'):
    raise SystemExit('SENTINEL_TEST_PLATFORM must be linux/arm64 or linux/amd64')
release_sha = sha + ('-' + platform.replace('/', '-') if platform else '')
env = {**os.environ, 'BUILDX_CONFIG': str(root / '.cache/buildx'),
       'BASE_URL': 'http://127.0.0.1:8080', 'EXPECT_FAULT': 'false',
       'APP_VERSION': release_sha + '-stable', 'FAULT_VERSION': release_sha + '-fault',
       'SENTINEL_MOCK_IMAGE': 'sentinel-mock:' + release_sha}
if platform:
    env['DOCKER_DEFAULT_PLATFORM'] = platform
Path(env['BUILDX_CONFIG']).mkdir(parents=True, exist_ok=True)
# Compose reads the ignored local .env. Never print it or docker inspect environment values.
token = env.get('ADMIN_TOKEN', '')
if not token and (root / '.env').exists():
    for line in (root / '.env').read_text().splitlines():
        if line.startswith('ADMIN_TOKEN='):
            token = line.partition('=')[2]
if not token:
    raise SystemExit('Set ADMIN_TOKEN in environment or ignored .env')
base = 'http://127.0.0.1:8080'
summary = {'project': project, 'platform': platform or 'host-native', 'releases': []}

def command(args, capture=False):
    return subprocess.run(args, cwd=root, env=env, check=True, text=True,
                          stdout=subprocess.PIPE if capture else None).stdout

def compose(fault, *args, capture=False):
    files = ['-f', 'compose.yaml']
    if fault:
        files += ['-f', 'compose.fault.yaml']
    return command(['docker', 'compose', '-p', project, *files, *args], capture)

def get(path, code=200, auth=None, method='GET', data=None):
    headers = {'Authorization': 'Bearer ' + auth} if auth else {}
    req = urllib.request.Request(base + path, headers=headers, method=method, data=data)
    try:
        response = urllib.request.urlopen(req, timeout=5)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        body = json.load(response)
        assert response.code == code, (path, response.code, body)
        assert len(response.headers.get_all('X-Request-ID', [])) == 1
        assert len(response.headers.get_all('X-Sentinel-Version', [])) == 1
        return body, response.headers['X-Sentinel-Version']

try:
    for release in ['stable', 'fault', 'recovered']:
        fault = release == 'fault'
        tag = release_sha + ('-fault' if fault else '-stable')
        env['SENTINEL_GATEWAY_IMAGE'] = 'sentinel-gateway:' + tag
        if release != 'recovered':
            compose(fault, '--progress', 'plain', 'build')
        compose(fault, 'up', '--no-build', '-d', '--wait', '--wait-timeout', '120')
        command(['bash', 'scripts/smoke.sh'] if not fault else
                ['env', 'EXPECT_FAULT=true', 'bash', 'scripts/smoke.sh'])
        version, header = get('/version')
        assert version['version'] == tag == header
        get('/admin/status', 401, 'invalid')
        admin, _ = get('/admin/status', auth=token)
        assert admin['version'] == tag
        assert sorted(admin['routes']) == ['orders', 'products', 'users']
        assert token not in json.dumps(admin)
        if not fault:
            body, _ = get('/orders/42?demo=yes', method='POST', data=b'container-echo')
            assert body['body'] == 'container-echo' and body['query'] == {'demo': ['yes']}
        if release == 'stable' and env.get('K6_IMAGE'):
            host_arch = command(['docker', 'info', '--format', '{{.Architecture}}'], True).strip()
            load_platform = 'linux/arm64' if host_arch in ('arm64', 'aarch64') else 'linux/amd64'
            command(['docker', 'run', '--rm', '--platform', load_platform, '--network', project + '_private',
                     '-e', 'BASE_URL=http://gateway:8080', '-e', 'STABLE=true', '-e', 'DURATION=30s',
                     '-v', str(root/'tests/load.js') + ':/work/load.js:ro',
                     env['K6_IMAGE'], 'run', '/work/load.js'])
        cid = compose(fault, 'ps', '-q', 'gateway', capture=True).strip()
        # Inspect only runtime controls, never the secret-containing environment.
        inspection = command(['docker', 'inspect', '--format',
            '{{json .Config.User}} {{json .HostConfig.ReadonlyRootfs}} {{json .HostConfig.CapDrop}} {{json .State.Health.Status}}', cid], True).strip()
        assert '10001' in inspection and 'true' in inspection and 'healthy' in inspection
        image = command(['docker', 'inspect', '--format', '{{.Image}}', cid], True).strip()
        logs = compose(fault, 'logs', '--no-color', 'gateway', capture=True)
        assert token not in logs, 'Admin token appeared in logs'
        statuses = {'/health': 200, '/users': 200, '/products': 502 if fault else 200, '/orders': 502 if fault else 200}
        for path, status in statuses.items():
            _, observed_version = get(path, status)
            assert observed_version == tag
        summary['releases'].append({'http_status': statuses, 'release': release, 'version': tag, 'image_id': image,
                                    'controls': inspection})
        print(json.dumps(summary['releases'][-1]), flush=True)
    assert summary['releases'][0]['image_id'] != summary['releases'][1]['image_id']
    assert summary['releases'][0]['image_id'] == summary['releases'][2]['image_id']
    print('Container integration passed. Local recovery was a deliberate stable redeployment.', flush=True)
finally:
    compose(False, 'down', '--remove-orphans')
    (root/('evidence/local/container-summary' + ('-' + platform.replace('/', '-') if platform else '') + '.json')).write_text(json.dumps(summary, indent=2)+'\n')
