#!/usr/bin/env python3
"""Actual Android-compiled kit handler, host-only Android/auth/provider shims.
Build debug first. Generated private temporary files only; no device interaction.
"""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
kotlin = root / 'apps/docorg/build/app/tmp/kotlin-classes/debug'
source = root / 'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/ExperimentalRecoveryFileBridge.kt'
bytecode = kotlin / 'dev/docorg/docorg/ExperimentalRecoveryFileBridge.class'
assert bytecode.is_file() and bytecode.stat().st_mtime_ns >= source.stat().st_mtime_ns, 'Rebuild debug before testing actual handler'
capability_source = source.with_name('ExperimentalLocalDocumentCapability.kt')
capability_class = bytecode.with_name('ExperimentalLocalDocumentCapability.class')
assert capability_class.is_file() and capability_class.stat().st_mtime_ns >= capability_source.stat().st_mtime_ns, 'Rebuild shared local capability before testing'
stdlib = list((root / '.toolchains/gradle-cache/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/2.4.0').glob('*/*.jar'))
assert len(stdlib) == 1
base = root / 'tools/archive-channel-proof/stubs'
overrides = root / 'tools/recovery-channel-proof/stubs'
stubs = {path.relative_to(base): path for path in base.rglob('*.java')}
stubs.update({path.relative_to(overrides): path for path in overrides.rglob('*.java')})
owner = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalRecoveryKitFile.java'
input_owner = owner.with_name('ExperimentalRecoveryKitInput.java')
proof = root / 'tools/recovery-channel-proof/RecoveryChannelProof.java'
with tempfile.TemporaryDirectory(prefix='docsafe-recovery-channel-') as temporary:
    directory = Path(temporary)
    classes, data = directory / 'classes', directory / 'data'
    classes.mkdir(mode=0o700)
    data.mkdir(mode=0o700)
    classpath = os.pathsep.join(map(str, [kotlin, stdlib[0]]))
    sources = list(stubs.values()) + [owner, input_owner, proof]
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-cp', classpath, '-d', str(classes), *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx96m', '-cp', os.pathsep.join([str(classes), classpath]),
        'RecoveryChannelProof', str(data)], capture_output=True, text=True, timeout=60)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-8000:])
        result.check_returncode()
    assert 'PASS_RECOVERY_CHANNEL cases=24' in result.stdout
evidence = root / '.local/verification/recovery-native-channel.json'
evidence.parent.mkdir(parents=True, exist_ok=True)
evidence.write_text(json.dumps({
    'source_sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
    'class_sha256': hashlib.sha256(bytecode.read_bytes()).hexdigest(),
    'local_capability_source_sha256': hashlib.sha256(capability_source.read_bytes()).hexdigest(),
    'local_capability_class_sha256': hashlib.sha256(capability_class.read_bytes()).hexdigest(),
    'owner_sha256': hashlib.sha256(owner.read_bytes()).hexdigest(),
    'input_sha256': hashlib.sha256(input_owner.read_bytes()).hexdigest(),
    'proof_sha256': hashlib.sha256(proof.read_bytes()).hexdigest(),
    'shim_sha256': {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest() for path in stubs.values()},
    'host_cases': 24,
    'scope': 'Actual compiled Kotlin handler/Java owner, real generated host files; simulated Android/provider/auth/codec; no device or production admission',
}, indent=2) + '\n')
