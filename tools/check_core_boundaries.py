#!/usr/bin/env python3
"""Reject platform imports in the portable core; compilation/tests remain required."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
core = root / 'packages/vault_core/lib'
allowed_dart = {'async', 'collection', 'convert', 'core', 'math', 'typed_data'}
errors = []
files = sorted(core.rglob('*.dart'))
for path in files:
    for directive in re.finditer(r'\b(?:import|export)\s+([^;]+);', path.read_text()):
        for uri in re.findall(r'''['"]([^'"]+)['"]''', directive.group(1)):
            if uri.startswith('dart:'):
                valid = uri[5:] in allowed_dart
            elif uri.startswith('package:'):
                valid = uri.startswith('package:vault_core/')
            else:
                target = (path.parent / uri).resolve()
                valid = target.is_file() and core.resolve() in target.parents
            if not valid:
                errors.append(f'{path.relative_to(root)}: disallowed core dependency {uri}')
if errors:
    raise SystemExit('\n'.join(errors))
print(f'PASS: {len(files)} portable-core files have only permitted imports/exports')
print('Limit: source boundary check, not a security or cross-platform runtime proof.')
