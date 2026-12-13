#!/usr/bin/env python3
"""Render only known placeholders, never evaluate shell expressions."""
import json, os, re
from pathlib import Path
root = Path(__file__).resolve().parents[1]
def render(env, release):
    values = dict(env)
    values['IMAGE_URI'] = '<IMAGE1_NAME>'
    for name in ('users', 'products', 'orders'):
        values[name.upper() + '_UPSTREAMS'] = release[name]
    template = (root / 'deploy/taskdef.template.json').read_text()
    def replace(m):
        value = values[m[1]]
        return json.dumps(str(value))[1:-1]
    result = re.sub(r'\$\{([A-Z_]+)\}', replace, template)
    parsed = json.loads(result)
    assert parsed['containerDefinitions'][0]['image'] == '<IMAGE1_NAME>'
    return parsed
if __name__ == '__main__':
    release = json.loads((root/'deploy/release.json').read_text())
    Path('taskdef.json').write_text(json.dumps(render(os.environ, release), indent=2)+'\n')
