#!/usr/bin/env python3
"""Run actual native invalidation join helper, including concurrent callbacks."""
from pathlib import Path
import hashlib
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
sources = [root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalJoinedInvalidation.java',
           root / 'tools/recovery-channel-proof/JoinedInvalidationProof.java']
with tempfile.TemporaryDirectory(prefix='docsafe-invalidation-') as temp:
    subprocess.run([str(java/'javac'), '-Xlint:all', '-d', temp, *map(str,sources)], check=True, timeout=30)
    result = subprocess.run([str(java/'java'), '-cp', temp, 'JoinedInvalidationProof'],
                            check=True, capture_output=True, text=True, timeout=30)
    print(result.stdout.strip())
    assert 'PASS_JOINED_INVALIDATION cases=9 race_rounds=100' in result.stdout
record = {'host_cases':9, 'race_rounds':100,
          'source_sha256':{str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sources},
          'scope':'Actual native join helper only; no Android/root/store durability admission'}
(root/'.local/verification/joined-invalidation.json').write_text(json.dumps(record,indent=2)+'\n')
