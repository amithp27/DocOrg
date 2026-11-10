#!/usr/bin/env python3
"""Compile/run owned Java storage candidate against synthetic host fixtures."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
JAVA = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
SOURCE = ROOT / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java'
PROOF = ROOT / 'tools/storage-proof/StorageCoordinatorProof.java'

with tempfile.TemporaryDirectory(prefix='docsafe-storage-classes-') as output:
    subprocess.run([str(JAVA / 'javac'), '-Xlint:all', '-d', output, str(SOURCE), str(PROOF)], check=True)
    subprocess.run([str(JAVA / 'java'), '-cp', output, 'StorageCoordinatorProof'], check=True, timeout=180)
