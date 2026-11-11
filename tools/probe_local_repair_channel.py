#!/usr/bin/env python3
"""Actual compiled repair broker + regular files, explicit Android/codec shims."""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
kotlin = root / 'apps/docorg/build/app/tmp/kotlin-classes/debug'
native = root / 'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/ExperimentalLocalRepairBridge.kt'
compiled = kotlin / 'dev/docorg/docorg/ExperimentalLocalRepairBridge.class'
assert compiled.stat().st_mtime_ns >= native.stat().st_mtime_ns, 'Build actual native broker first'
stdlib = list((root / '.toolchains/gradle-cache/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/2.4.0').glob('*/*.jar'))
assert len(stdlib) == 1
stubs = root / 'tools/archive-channel-proof/stubs'
sources = [stubs / name for name in [
    'android/os/Build.java', 'android/os/Handler.java', 'android/os/Looper.java',
    'io/flutter/embedding/android/FlutterActivity.java',
    'io/flutter/plugin/common/MethodCall.java', 'io/flutter/plugin/common/MethodChannel.java']]
debug = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg'
sources += [debug / name for name in [
    'storage/ExperimentalStorageCoordinator.java',
    'keys/ExperimentalEnrollmentRegistry.java', 'storage/ExperimentalLocalRepairSource.java']]
sources += [root / 'tools/recovery-channel-proof' / name for name in [
    'LocalRepairSourceProof.java', 'LocalRepairChannelProof.java']]
with tempfile.TemporaryDirectory(prefix='docsafe-local-repair-channel-') as temporary:
    directory = Path(temporary).resolve()
    classes, data = directory / 'classes', directory / 'data'
    classes.mkdir(mode=0o700)
    data.mkdir(mode=0o700)
    classpath = os.pathsep.join(map(str, [kotlin, stdlib[0]]))
    subprocess.run([str(java / 'javac'), '-Xlint:all', '-cp', classpath, '-d', str(classes),
                    *map(str, sources)], check=True, timeout=30)
    result = subprocess.run([str(java / 'java'), '-Xmx96m', '-cp', os.pathsep.join([str(classes), classpath]),
                             'LocalRepairChannelProof', str(data)],
                            capture_output=True, text=True, timeout=60)
    print(result.stdout.strip())
    if result.returncode:
        print(result.stderr[-6000:])
        result.check_returncode()
    assert 'PASS_LOCAL_REPAIR_CHANNEL cases=17' in result.stdout
(root / '.local/verification/local-repair-native-channel.json').write_text(json.dumps({
    'host_cases': 17, 'scope': 'Actual compiled broker/helper/generated files; Android/codec shims, no device/AEAD/admission proof',
    'source_sha256': {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
                      for path in [native] + sources},
    'compiled_sha256': hashlib.sha256(compiled.read_bytes()).hexdigest(),
}, indent=2) + '\n')
