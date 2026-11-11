#!/usr/bin/env python3
"""Keep fictional review adapters out of normal and Android developer entries."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / 'apps/docorg/lib'
DIRECTIVE = re.compile(r'\b(?:import|export|part)\s+([^;]+);')


def reachable(entry):
    seen, pending = set(), [LIB / entry]
    while pending:
        path = pending.pop().resolve()
        if path in seen:
            continue
        if not path.is_file() or LIB.resolve() not in path.parents:
            raise SystemExit(f'Invalid app dependency: {path}')
        seen.add(path)
        for directive in DIRECTIVE.findall(path.read_text()):
            for uri in re.findall(r'''['"]([^'"]+)['"]''', directive):
                if uri.startswith('package:docorg/'):
                    pending.append(LIB / uri.removeprefix('package:docorg/'))
                elif ':' not in uri:
                    pending.append(path.parent / uri)
    return seen


for entry in ('main.dart', 'enrolled_wallet_main.dart', 'storage_bridge_probe_main.dart'):
    paths = reachable(entry)
    forbidden = [p for p in paths if p.name.startswith('ui_review_')]
    if forbidden:
        raise SystemExit(f'{entry} imports fictional adapters: {forbidden}')
    print(f'PASS: {entry}: {len(paths)} app files, no UI-review imports')
paths = reachable('ui_review_main.dart')
assert LIB.resolve() / 'dev/ui_review_adapters.dart' in paths
for name in ('ui_review_main.dart', 'dev/ui_review_adapters.dart'):
    text = (LIB / name).read_text()
    assert "if (!kDebugMode) throw StateError('UI review requires a debug build')" in text, name
print('PASS: explicit review entry and sample root reject non-debug builds')
print('Limit: source import/guard check; not runtime isolation or a security audit.')
