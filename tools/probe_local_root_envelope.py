#!/usr/bin/env python3
"""Host JCE envelope checks; not Android Keystore/authentication evidence."""
from pathlib import Path
import subprocess
import tempfile
ROOT = Path(__file__).resolve().parent.parent
JAVA = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
with tempfile.TemporaryDirectory(prefix='docsafe-local-root-') as output:
    subprocess.run([str(JAVA/'javac'), '-Xlint:all', '-d', output,
        str(ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/keys/ExperimentalLocalRootEnvelope.java'),
        str(ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/keys/ExperimentalLocalRootPolicy.java'),
        str(ROOT/'tools/key-proof/LocalRootEnvelopeProof.java')], check=True)
    subprocess.run([str(JAVA/'java'), '-cp', output, 'LocalRootEnvelopeProof'], check=True, timeout=30)
