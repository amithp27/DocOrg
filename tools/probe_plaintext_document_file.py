#!/usr/bin/env python3
"""Bounded-heap actual Java helper proof. Run under tools/resource_job.py."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
sources = [root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalPlaintextDocumentFile.java',
           root / 'tools/plaintext-file-proof/PlaintextDocumentFileProof.java']
with tempfile.TemporaryDirectory(prefix='docsafe-plaintext-owner-') as temporary:
    directory = Path(temporary)
    classes, data = directory / 'classes', directory / 'data'
    classes.mkdir(mode=0o700)
    data.mkdir(mode=0o700)
    subprocess.run([str(java / 'javac'), '-J-Xmx64m', '-Xlint:all', '-d', str(classes), *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', str(classes),
                             'PlaintextDocumentFileProof', str(data)], capture_output=True, text=True, timeout=45)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-3000:])
        result.check_returncode()
    assert 'PASS_PLAINTEXT_DOCUMENT_FILE cases=21' in result.stdout
evidence = root / '.local/verification/plaintext-document-native-helper.json'
evidence.parent.mkdir(parents=True, exist_ok=True)
evidence.write_text(json.dumps({'source_sha256': {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
                                              for path in sources}, 'host_cases': 21,
    'scope': 'Actual Java owner + generated host files; structural readback only, not digest/Android/provider/auth/export admission'}, indent=2)+'\n')
