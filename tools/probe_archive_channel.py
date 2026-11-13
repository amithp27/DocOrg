#!/usr/bin/env python3
"""Test actual Android-compiled bridge bytecode with explicit host-only shims.
No fixture source belongs in an APK. Build debug before running this proof.
"""
from pathlib import Path
import os
import subprocess
import tempfile
import hashlib
import json

ROOT = Path(__file__).resolve().parent.parent
JAVA = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
KOTLIN = ROOT / 'apps/docorg/build/app/tmp/kotlin-classes/debug'
SOURCE = ROOT / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage'
STUBS = ROOT / 'tools/archive-channel-proof/stubs'
stdlib = list((ROOT / '.toolchains/gradle-cache/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/2.4.0').glob('*/*.jar'))
assert len(stdlib) == 1 and (KOTLIN / 'dev/docorg/docorg/ExperimentalArchiveDestinationBridge.class').is_file()
bridge_source = ROOT / 'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/ExperimentalArchiveDestinationBridge.kt'
bridge_class = KOTLIN / 'dev/docorg/docorg/ExperimentalArchiveDestinationBridge.class'
assert bridge_class.stat().st_mtime_ns >= bridge_source.stat().st_mtime_ns, 'Rebuild the debug target before testing compiled bridge bytecode'
with tempfile.TemporaryDirectory(prefix='docsafe-archive-bridge-') as temporary:
    base = Path(temporary).resolve()
    classes, data = base / 'classes', base / 'data'
    classes.mkdir(mode=0o700)
    data.mkdir(mode=0o700)
    compile_classpath = os.pathsep.join(map(str, [KOTLIN, stdlib[0]]))
    sources = sorted(STUBS.rglob('*.java')) + [SOURCE / 'ExperimentalStorageCoordinator.java', SOURCE / 'ExperimentalOwnedArchive.java', ROOT / 'tools/archive-channel-proof/ArchiveChannelProof.java']
    subprocess.run([str(JAVA / 'javac'), '-Xlint:all', '-cp', compile_classpath, '-d', str(classes), *map(str, sources)], check=True)
    classpath = os.pathsep.join(map(str, [classes, KOTLIN, stdlib[0]]))
    subprocess.run([str(JAVA / 'java'), '-cp', classpath, 'ArchiveChannelProof', str(data)], check=True, timeout=60)
    record = {'host_cases': 10, 'source_sha256': hashlib.sha256(bridge_source.read_bytes()).hexdigest(),
              'class_sha256': hashlib.sha256(bridge_class.read_bytes()).hexdigest(),
              'kotlin_stdlib_sha256': hashlib.sha256(stdlib[0].read_bytes()).hexdigest(),
              'publisher_shim_sha256': hashlib.sha256((STUBS / 'dev/docorg/docorg/storage/ExperimentalArchiveRename.java').read_bytes()).hexdigest(),
              'scope': 'Actual compiled bridge; host auth/Android/message and publication primitive shims; not JNI/device admission'}
    evidence = ROOT / '.local/verification/archive-native-bytecode-proof.json'
    evidence.parent.mkdir(parents=True, exist_ok=True)
    evidence.write_text(json.dumps(record, indent=2)+'\n')
