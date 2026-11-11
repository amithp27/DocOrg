#!/usr/bin/env python3
"""Actual Java encrypted handoff helpers, real generated host files/leases only."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
storage = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage'
names = ['ExperimentalStorageCoordinator.java', 'ExperimentalOwnedArchive.java',
         'ExperimentalRecoveryKitFile.java', 'ExperimentalEncryptedArchiveFile.java',
         'ExperimentalPublishedArchiveInput.java']
sources = [storage / name for name in names] + [root / 'tools/recovery-kit-proof/RecoveryKitFileProof.java',
    root / 'tools/recovery-channel-proof/ArchiveHandoffFileProof.java']
with tempfile.TemporaryDirectory(prefix='docsafe-handoff-files-') as temporary:
    directory = Path(temporary).resolve()
    classes, data = directory / 'classes', directory / 'data'
    classes.mkdir(mode=0o700)
    data.mkdir(mode=0o700)
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-d', str(classes), *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', str(classes),
        'ArchiveHandoffFileProof', str(data)], capture_output=True, text=True, timeout=45)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-6000:])
        result.check_returncode()
    assert 'PASS_ARCHIVE_HANDOFF_FILES cases=14' in result.stdout
evidence = root / '.local/verification/archive-handoff-native-helpers.json'
evidence.parent.mkdir(parents=True, exist_ok=True)
evidence.write_text(json.dumps({'source_sha256': {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
    for path in sources}, 'host_cases': 14,
    'scope': 'Actual Java owners + real generated host files/leases; no Android provider/auth/Flutter/AEAD/device admission'}, indent=2)+'\n')
