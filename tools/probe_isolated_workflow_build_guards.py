#!/usr/bin/env python3
"""Exercise actual offline Gradle configuration guards; no install or auth test."""
import base64
import datetime
import json
import os
from pathlib import Path
import subprocess

from resource_job import inherited_lease_fd

ROOT = Path(__file__).resolve().parents[1]

def main():
    lease = inherited_lease_fd()
    folder = ROOT / '.local/verification/physical-workflows-20261113/build-guards'
    folder.mkdir(parents=True, exist_ok=False)
    env = os.environ.copy()
    env.update(JAVA_HOME=str(ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home'),
               ANDROID_HOME=str(ROOT / '.toolchains/android-sdk'),
               ANDROID_SDK_ROOT=str(ROOT / '.toolchains/android-sdk'),
               GRADLE_USER_HOME=str(ROOT / '.toolchains/gradle-cache'))
    cases = [
        ('normal-positive', ':app:help', 'lib/enrolled_wallet_main.dart', ['DOCSAFE_SOURCE_PILOT=true'], None),
        ('isolated-positive', ':app:help', 'lib/enrolled_wallet_main.dart', ['DOCSAFE_SOURCE_PILOT=true', 'DOCSAFE_ISOLATED_TEST_AUTH=true'], None),
        ('release-refused', ':app:assembleRelease', 'lib/enrolled_wallet_main.dart', ['DOCSAFE_SOURCE_PILOT=true', 'DOCSAFE_ISOLATED_TEST_AUTH=true'], 'Isolated workflow authentication is debug-only'),
        ('wrong-entry-refused', ':app:help', 'lib/main.dart', ['DOCSAFE_SOURCE_PILOT=true', 'DOCSAFE_ISOLATED_TEST_AUTH=true'], 'Isolated workflow authentication requires the explicit source-pilot wallet target'),
        ('malformed-refused', ':app:help', 'lib/enrolled_wallet_main.dart', ['DOCSAFE_SOURCE_PILOT=true', 'DOCSAFE_ISOLATED_TEST_AUTH=invalid'], 'Invalid isolated workflow authentication configuration'),
        ('duplicate-refused', ':app:help', 'lib/enrolled_wallet_main.dart', ['DOCSAFE_SOURCE_PILOT=true', 'DOCSAFE_ISOLATED_TEST_AUTH=true', 'DOCSAFE_ISOLATED_TEST_AUTH=false'], 'Invalid isolated workflow authentication configuration'),
    ]
    results = []
    for name, task, target, values, refusal in cases:
        print('START', name, flush=True)
        encoded = ','.join(base64.b64encode(v.encode()).decode() for v in values)
        cmd = ['./gradlew', '--offline', '--no-daemon', '--max-workers=1', '--dry-run',
               '-Dorg.gradle.jvmargs=-Xmx512m -XX:MaxMetaspaceSize=256m -XX:ActiveProcessorCount=1',
               task, '-Ptarget=' + target, '-Pdart-defines=' + encoded]
        with (folder / (name + '.log')).open('w') as output:
            result = subprocess.run(cmd, cwd=ROOT / 'apps/docorg/android', env=env,
                                    stdout=output, stderr=subprocess.STDOUT,
                                    pass_fds=(lease,), timeout=120)
        output = (folder / (name + '.log')).read_text()
        passed = result.returncode == 0 if refusal is None else result.returncode != 0 and refusal in output
        results.append(dict(name=name, exit=result.returncode, status='PASS' if passed else 'FAIL'))
        (folder / 'report.json').write_text(json.dumps(dict(results=results,
            scope='Real Gradle configuration; no tasks compiled/installed; no genuine authentication acceptance',
            observed_at=datetime.datetime.now(datetime.timezone.utc).isoformat()), indent=2) + '\n')
        print(results[-1], flush=True)
        if not passed:
            raise SystemExit('Guard expectation failed: ' + name)

if __name__ == '__main__':
    main()
