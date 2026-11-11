#!/usr/bin/env python3
"""Actual key-independent local source: generated files/process locks only."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
debug = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg'
sources = [debug / name for name in [
    'storage/ExperimentalStorageCoordinator.java',
    'keys/ExperimentalEnrollmentRegistry.java',
    'storage/ExperimentalLocalRepairSource.java']]
sources.append(root / 'tools/recovery-channel-proof/LocalRepairSourceProof.java')
with tempfile.TemporaryDirectory(prefix='docsafe-local-repair-') as temporary:
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-d', temporary,
                    *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', temporary,
                             'LocalRepairSourceProof'],
                            capture_output=True, text=True, timeout=60)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-6000:])
        result.check_returncode()
    assert 'PASS_LOCAL_REPAIR_SOURCE cases=15' in result.stdout
evidence = root / '.local/verification/local-repair-source.json'
evidence.parent.mkdir(parents=True, exist_ok=True)
evidence.write_text(json.dumps({
    'source_sha256': {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
                      for path in sources},
    'host_cases': 15,
    'scope': 'Actual Java source/generated regular files/process locks; no AEAD/Keystore/Android/channel/repair admission'
}, indent=2) + '\n')
