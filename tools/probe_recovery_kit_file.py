#!/usr/bin/env python3
"""Exercise actual Java kit-file owner with generated private host files only."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
owner = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalRecoveryKitFile.java'
proof = root / 'tools/recovery-kit-proof/RecoveryKitFileProof.java'
with tempfile.TemporaryDirectory(prefix='docsafe-kit-owner-') as temporary:
    directory = Path(temporary)
    classes = directory / 'classes'
    classes.mkdir()
    subprocess.run([str(java/'javac'), '-Xlint:all', '-d', str(classes), str(owner), str(proof)], check=True, timeout=30)
    result = subprocess.run([str(java/'java'), '-Xmx64m', '-cp', str(classes), 'RecoveryKitFileProof', str(directory)],
                            check=True, capture_output=True, text=True, timeout=45)
    assert 'PASS_RECOVERY_KIT_FILE cases=9' in result.stdout
    print(result.stdout.strip())
evidence = root / '.local/verification/recovery-kit-native-owner.json'
evidence.parent.mkdir(parents=True, exist_ok=True)
evidence.write_text(json.dumps({'owner_sha256': hashlib.sha256(owner.read_bytes()).hexdigest(),
    'proof_sha256': hashlib.sha256(proof.read_bytes()).hexdigest(), 'host_cases': 9,
    'scope': 'actual Java owner/host files; no Android provider/auth/Flutter/device admission'}, indent=2)+'\n')
