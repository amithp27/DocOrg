#!/usr/bin/env python3
"""Compile/run bounded synthetic enrollment journal process-exit checks."""
from pathlib import Path
import subprocess
import tempfile
ROOT = Path(__file__).resolve().parent.parent
JAVA = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
with tempfile.TemporaryDirectory(prefix='docsafe-enrollment-classes-') as output:
    sources = [
        ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
        ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/keys/ExperimentalEnrollmentRegistry.java',
        ROOT/'tools/key-proof/EnrollmentRegistryProof.java',
    ]
    subprocess.run([str(JAVA/'javac'),'-Xlint:all','-d',output,*map(str,sources)],check=True)
    subprocess.run([str(JAVA/'java'),'-cp',output,'EnrollmentRegistryProof'],check=True,timeout=90)
