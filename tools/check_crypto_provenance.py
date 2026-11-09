#!/usr/bin/env python3
"""Verify pinned vendor bytes. Integrity inventory, not an audit/signature proof."""
from pathlib import Path
import hashlib
import json
root = Path(__file__).resolve().parents[1]
source = root / 'third_party/sodium'
manifest = json.loads((source / 'DOCORG_UPSTREAM.json').read_text())
expected_paths = {r['path'] for r in manifest['files']}
allowed_docs = {'DOCORG_PATCH.md', 'DOCORG_UPSTREAM.json'}
actual_paths = {str(p.relative_to(source)) for p in source.rglob('*') if p.is_file()}
if actual_paths != expected_paths | allowed_docs:
    raise SystemExit('Unexpected/missing files in pinned sodium source')
for row in manifest['files']:
    digest = hashlib.sha256((source / row['path']).read_bytes()).hexdigest()
    if digest != row['pinnedSha256']:
        raise SystemExit('Pinned sodium bytes changed: ' + row['path'])
provenance = json.loads((root / 'packages/vault_crypto/provenance.json').read_text())
js = root / 'packages/vault_crypto/test/vendor/sodium.js'
if hashlib.sha512(js.read_bytes()).hexdigest() != provenance['browserArtifactSha512']:
    raise SystemExit('Pinned browser sodium bytes changed')
print(f'PASS: {len(expected_paths)} pinned sodium source files and browser artifact hash')
print('Limits: no upstream signature, browser source rebuild or security audit evidence.')
