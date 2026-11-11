#!/usr/bin/env python3
"""Actual selected-archive Java owner; generated host files, no device claim."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
storage = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage'
sources = [storage / (name + '.java') for name in [
    'ExperimentalRecoveryKitFile', 'ExperimentalEncryptedArchiveFile',
    'ExperimentalSelectedArchiveInput']]
sources += [root / 'tools/recovery-kit-proof/RecoveryKitFileProof.java',
            root / 'tools/recovery-channel-proof/SelectedArchiveInputProof.java']
with tempfile.TemporaryDirectory(prefix='docsafe-selected-archive-') as temporary:
    directory = Path(temporary).resolve()
    classes, data = directory / 'classes', directory / 'data'
    classes.mkdir(mode=0o700)
    data.mkdir(mode=0o700)
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-d', str(classes),
                    *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', str(classes),
                             'SelectedArchiveInputProof', str(data)],
                            capture_output=True, text=True, timeout=45)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-6000:])
        result.check_returncode()
    assert 'PASS_SELECTED_ARCHIVE_INPUT cases=16' in result.stdout
evidence = root / '.local/verification/selected-archive-input.json'
evidence.parent.mkdir(parents=True, exist_ok=True)
evidence.write_text(json.dumps({
    'source_sha256': {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
                      for path in sources},
    'host_cases': 16,
    'scope': 'Actual Java owner + generated host files; no Android provider/auth/AEAD/device admission'
}, indent=2) + '\n')
