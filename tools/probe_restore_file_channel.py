#!/usr/bin/env python3
"""Actual compiled standalone restore input broker, explicit host Android shims."""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root/'.toolchains/jdk-21.0.13+9/Contents/Home/bin'
kotlin = root/'apps/docorg/build/app/tmp/kotlin-classes/debug'
native = root/'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg'
names = ['ExperimentalRestoreFileBridge', 'ExperimentalLocalDocumentCapability']
for name in names:
    assert (kotlin/('dev/docorg/docorg/'+name+'.class')).stat().st_mtime_ns >= (native/(name+'.kt')).stat().st_mtime_ns, 'Rebuild actual native code first'
stdlib = list((root/'.toolchains/gradle-cache/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/2.4.0').glob('*/*.jar'))
assert len(stdlib)==1
stubs = {}
for folder in ['archive-channel-proof','recovery-channel-proof']:
    base = root/'tools'/folder/'stubs'
    stubs.update({p.relative_to(base):p for p in base.rglob('*.java')})
storage = root/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage'
sources = list(stubs.values()) + [storage/(name+'.java') for name in [
    'ExperimentalRecoveryKitFile','ExperimentalRecoveryKitInput','ExperimentalEncryptedArchiveFile','ExperimentalSelectedArchiveInput']]
sources.append(root/'tools/recovery-channel-proof/RestoreFileChannelProof.java')
with tempfile.TemporaryDirectory(prefix='docsafe-restore-channel-') as temp:
    directory=Path(temp).resolve();classes=directory/'classes';data=directory/'data'
    classes.mkdir(mode=0o700);data.mkdir(mode=0o700)
    classpath=os.pathsep.join(map(str,[kotlin,stdlib[0]]))
    subprocess.run([str(java/'javac'),'-Xlint:all','-cp',classpath,'-d',str(classes),*map(str,sources)],check=True,timeout=30)
    result=subprocess.run([str(java/'java'),'-Xmx96m','-cp',os.pathsep.join([str(classes),classpath]),
                           'RestoreFileChannelProof',str(data)],capture_output=True,text=True,timeout=60)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-6000:]);result.check_returncode()
    assert 'PASS_RESTORE_FILE_CHANNEL cases=16' in result.stdout
record={'host_cases':16,'scope':'Actual compiled broker/capability/helpers + real generated host files; Android/provider/auth/codec shims, no device admission',
        'source_sha256':{str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest()
                         for p in [native/(name+'.kt') for name in names]+sources},
        'class_sha256':{name:hashlib.sha256((kotlin/('dev/docorg/docorg/'+name+'.class')).read_bytes()).hexdigest() for name in names}}
(root/'.local/verification/restore-file-native-channel.json').write_text(json.dumps(record,indent=2)+'\n')
