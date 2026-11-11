#!/usr/bin/env python3
"""Run bounded native token admission proof under resource_job.py."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
java = root / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
sources = [root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalOriginalTargetTokens.java',
           root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalOriginalFileHint.java',
           root / 'tools/original-target-proof/OriginalTargetTokensProof.java']
with tempfile.TemporaryDirectory(prefix='docsafe-original-tokens-') as temporary:
    subprocess.run([str(java / 'javac'), '-J-Xmx64m', '-Xlint:all', '-d', temporary,
                    *map(str, sources)], check=True, timeout=30)
    subprocess.run([str(java / 'java'), '-Xmx64m', '-cp', temporary,
                    'OriginalTargetTokensProof'], check=True, timeout=30)
