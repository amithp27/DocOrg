#!/usr/bin/env python3
"""Generated credential on fresh owned DocSafe AVD only. Never prints secrets."""
from pathlib import Path
import json
import os
import secrets
import subprocess

ROOT = Path(__file__).resolve().parents[1]
ADB = ROOT / '.toolchains/android-sdk/platform-tools/adb'
SERIAL, AVD, PACKAGE = 'emulator-5580', 'docsafe-api35', 'dev.docorg.docorg'


def public(*args):
    return subprocess.check_output([str(ADB), '-s', SERIAL, *args], timeout=20).decode().strip()


if (public('emu', 'avd', 'name').splitlines()[0] != AVD
        or public('shell', 'getprop', 'ro.kernel.qemu') != '1'
        or public('shell', 'getprop', 'ro.build.version.sdk') != '35'):
    raise RuntimeError('Refuse any device except the owned API35 DocSafe emulator')
credential = ROOT / '.local/android-user/docsafe-generated-test-credential.json'
if credential.exists():
    state = json.loads(credential.read_text())
    if state['serial'] != SERIAL or state['avd'] != AVD or state['status'] != 'ready':
        raise RuntimeError('Private credential state requires reconciliation; no retry/reset')
    print('Existing owned generated-test credential retained; no change.')
    raise SystemExit(0)
names = public('exec-out', 'run-as', PACKAGE, 'ls', 'no_backup').splitlines()
if any(name.startswith('docsafe-enrollment-') for name in names):
    raise RuntimeError('Refuse credential setup after wallet provisioning')
state = {'serial': SERIAL, 'avd': AVD, 'scope': 'generated credential; owned empty emulator only',
         'status': 'pending', 'pin': str(secrets.randbelow(900000) + 100000)}
# Reserve before changing the OS, so a lost acknowledgement cannot lose the test
# credential. This ignored file is private; never emit it or native command output.
descriptor = os.open(credential, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
with os.fdopen(descriptor, 'w') as output:
    json.dump(state, output)
    output.write('\n')
try:
    result = subprocess.run([str(ADB), '-s', SERIAL, 'shell', 'locksettings', 'set-pin', state['pin']],
                            capture_output=True, timeout=25)
except subprocess.TimeoutExpired:
    state['status'] = 'uncertain'
    credential.write_text(json.dumps(state) + '\n')
    raise RuntimeError('Generated emulator credential outcome unknown; private record retained, no retry/reset') from None
if result.returncode != 0 or b'pin set' not in result.stdout.lower():
    state['status'] = 'refused_or_uncertain'
    credential.write_text(json.dumps(state) + '\n')
    raise RuntimeError('Emulator credential setup refused or unconfirmed; no fallback/guess/reset attempted')
state['status'] = 'ready'
credential.write_text(json.dumps(state) + '\n')
os.chmod(credential, 0o600)
print('Generated test credential configured on DocSafe emulator only; private record saved, value not logged.')
