#!/usr/bin/env python3
"""Actual compiled handoff + private publisher, host-only Android/auth shims."""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
kotlin = root / 'apps/docorg/build/app/tmp/kotlin-classes/debug'
native = root / 'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg'
names = ['ExperimentalArchiveHandoffBridge', 'ExperimentalLocalDocumentCapability', 'ExperimentalArchiveDestinationBridge']
for name in names:
    assert (kotlin / ('dev/docorg/docorg/'+name+'.class')).stat().st_mtime_ns >= (native / (name+'.kt')).stat().st_mtime_ns, 'Rebuild actual handoff code first'
stdlib = list((root / '.toolchains/gradle-cache/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/2.4.0').glob('*/*.jar'))
assert len(stdlib) == 1
stubs = {}
for directory in ['archive-channel-proof', 'recovery-channel-proof', 'handoff-channel-proof']:
    base = root / 'tools' / directory / 'stubs'
    stubs.update({path.relative_to(base): path for path in base.rglob('*.java')})
storage = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage'
helpers = [storage / (name+'.java') for name in ['ExperimentalStorageCoordinator','ExperimentalOwnedArchive',
    'ExperimentalRecoveryKitFile','ExperimentalRecoveryKitInput','ExperimentalEncryptedArchiveFile','ExperimentalPublishedArchiveInput']]
proof = root / 'tools/handoff-channel-proof/HandoffChannelProof.java'
with tempfile.TemporaryDirectory(prefix='docsafe-handoff-channel-') as temporary:
    directory = Path(temporary).resolve()
    classes, data = directory/'classes', directory/'data'
    classes.mkdir(mode=0o700)
    data.mkdir(mode=0o700)
    classpath = os.pathsep.join(map(str, [kotlin, stdlib[0]]))
    sources = list(stubs.values()) + helpers + [proof]
    subprocess.run([str(java/'javac'), '-Xlint:all', '-cp', classpath, '-d', str(classes), *map(str,sources)], check=True, timeout=30)
    result = subprocess.run([str(java/'java'), '-Xmx96m', '-cp', os.pathsep.join([str(classes),classpath]),
        'HandoffChannelProof', str(data)], text=True, capture_output=True, timeout=60)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-8000:])
        result.check_returncode()
    assert 'PASS_COMPILED_HANDOFF_CHANNEL cases=17' in result.stdout
record = {'host_cases':17, 'scope':'Actual compiled native handoff/private publisher/capability + real generated host IO; Android/provider/auth/codec shims, no device admission',
    'source_sha256': {str(path.relative_to(root)):hashlib.sha256(path.read_bytes()).hexdigest()
        for path in [native/(name+'.kt') for name in names]+sources},
    'class_sha256': {name:hashlib.sha256((kotlin/('dev/docorg/docorg/'+name+'.class')).read_bytes()).hexdigest() for name in names}}
evidence = root/'.local/verification/handoff-native-channel.json'
evidence.parent.mkdir(parents=True,exist_ok=True)
evidence.write_text(json.dumps(record,indent=2)+'\n')
