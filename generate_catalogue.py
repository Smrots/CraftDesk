"""Recompute catalogue sizes and Adler-32 values after changing source."""
import json
from pathlib import Path
import zlib
root=Path(__file__).resolve().parent
file=root/'repository.json'
manifest=json.loads(file.read_text())
for p in manifest['packages']:
    id=p['id']
    path={'craftdesk':'core/craftdesk.lua','craftdesk-repo':'craftdesk-repo.lua'}.get(id,f'packages/{id}.lua')
    raw=(root/path).read_bytes()
    p.update(bytes=len(raw),adler32=f'{zlib.adler32(raw):08x}')
file.write_text(json.dumps(manifest,indent=2)+'\n')
