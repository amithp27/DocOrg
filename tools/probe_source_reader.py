#!/usr/bin/env python3
"""Host checks of actual shared debug generated-source/input owners.
Android ContentResolver/provider and device behavior require separate evidence.
"""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
with tempfile.TemporaryDirectory(prefix='docsafe-source-host-') as temporary:
    root = Path(temporary).resolve()
    classes, fixtures = root/'classes', root/'fixtures'
    classes.mkdir()
    fixtures.mkdir()
    sources = [ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/source'/name
               for name in ['ExperimentalGeneratedSource.java','ExperimentalSourceInput.java','ExperimentalSourceLength.java','ExperimentalCaptureJpeg.java','ExperimentalCaptureTransfer.java','ExperimentalDetachedSourceCleanup.java']]
    sources.append(ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalJoinedInvalidation.java')
    proofs = [ROOT/'tools/source-proof'/name for name in ['GeneratedSourceProof.java','SourceInputProof.java','SourceLengthProof.java','CaptureJpegProof.java','CaptureTransferProof.java','DetachedSourceCleanupProof.java']]
    subprocess.run([str(JAVA/'javac'), '-Xlint:all', '-d', str(classes), *map(str,sources+proofs)], check=True)
    subprocess.run([str(JAVA/'java'), '-cp', str(classes), 'GeneratedSourceProof', str(fixtures)], check=True)
    subprocess.run([str(JAVA/'java'), '-cp', str(classes), 'SourceInputProof'], check=True)

    subprocess.run([str(JAVA/'java'), '-cp', str(classes), 'SourceLengthProof'], check=True)
    subprocess.run([str(JAVA/'java'), '-cp', str(classes), 'CaptureJpegProof'], check=True)
    subprocess.run([str(JAVA/'java'), '-cp', str(classes), 'CaptureTransferProof'], check=True)
    subprocess.run([str(JAVA/'java'), '-cp', str(classes), 'DetachedSourceCleanupProof'], check=True)
