#!/usr/bin/env python3
"""Generated native version/discovery refusal; no key or Android auth claims."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
sources = [root / name for name in [
    'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
    'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/keys/ExperimentalEnrollmentRegistry.java',
    'tools/key-proof/EnrollmentCompatibilityProof.java',
]]
with tempfile.TemporaryDirectory(prefix='docsafe-enrollment-compatibility-') as classes:
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-d', classes,
                    *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', classes,
                             'EnrollmentCompatibilityProof'], capture_output=True,
                            text=True, timeout=60)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-5000:])
        result.check_returncode()
    assert 'PASS_ENROLLMENT_COMPATIBILITY cases=58' in result.stdout
report = root / '.local/verification/enrollment-compatibility-native.json'
report.parent.mkdir(parents=True, exist_ok=True)
report.write_text(json.dumps({
    'source_sha256': {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
                      for p in sources},
    'host_cases': 58,
    'scope': 'Actual native public-header and read-only namespace refusal over generated files; record AEAD is placeholder, no Keystore/key existence/Android/future-format authenticity or migration admission',
}, indent=2) + '\n')
