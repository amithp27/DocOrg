#!/usr/bin/env python3
"""Generated native isolated preservation-target ownership/fault checks."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
sources = [root / name for name in [
    'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
    'tools/storage-proof/PreservationTargetProof.java',
]]
with tempfile.TemporaryDirectory(prefix='docsafe-preservation-target-') as classes:
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-d', classes,
                    *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', classes,
                             'PreservationTargetProof'], capture_output=True,
                            text=True, timeout=120)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-5000:])
        result.check_returncode()
    assert 'PASS_PRESERVATION_TARGET cases=23' in result.stdout
report = root / '.local/verification/preservation-target-native.json'
report.parent.mkdir(parents=True, exist_ok=True)
report.write_text(json.dumps({
    'source_sha256': {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
                      for p in sources},
    'host_cases': 23,
    'scope': 'Actual Java fresh headless target/create/readback and injected IO-boundary failures; generated files, no wallet AEAD, Android channel/device/power-loss or migration admission',
}, indent=2) + '\n')
