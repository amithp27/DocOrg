#!/usr/bin/env python3
"""Compile/run generated native preservation inventory/reader tests locally."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
sources = [root / name for name in [
    'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
    'tools/storage-proof/PreservationSourceProof.java',
]]
with tempfile.TemporaryDirectory(prefix='docsafe-preservation-source-') as classes:
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-d', classes,
                    *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', classes,
                             'PreservationSourceProof'], capture_output=True,
                            text=True, timeout=90)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-5000:])
        result.check_returncode()
    assert 'PASS_PRESERVATION_SOURCE cases=21' in result.stdout
report = root / '.local/verification/preservation-source-native.json'
report.parent.mkdir(parents=True, exist_ok=True)
report.write_text(json.dumps({
    'source_sha256': {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
                      for p in sources},
    'host_cases': 21,
    'scope': 'Actual Java pinned lease/enumeration/readers, generated files and sparse metadata limits; no AEAD, actual 8GiB read, Android channel/device/power-loss or migration admission',
}, indent=2) + '\n')
