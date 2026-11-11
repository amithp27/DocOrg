#!/usr/bin/env python3
"""Owned DocSafe AVD only: entry/refusal preservation, no auth or real data."""
from pathlib import Path
import hashlib
import json
import re
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
ADB = ROOT / '.toolchains/android-sdk/platform-tools/adb'
SERIAL, AVD, PACKAGE = 'emulator-5580', 'docsafe-api35', 'dev.docorg.docorg'
EVIDENCE = ROOT / '.local/verification'
EVIDENCE.mkdir(parents=True, exist_ok=True)


def adb(*args, input_bytes=None):
    return subprocess.run([str(ADB), '-s', SERIAL, *args], input=input_bytes,
                          capture_output=True, check=True, timeout=25).stdout


def launch():
    adb('shell', 'am', 'force-stop', PACKAGE)
    adb('shell', 'am', 'start', '-W', '-n', f'{PACKAGE}/.GeneratedWalletLauncher')
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        report = adb('shell', 'dumpsys', 'activity', '-p', PACKAGE, 'activities').decode()
        if len(report) > 1048576:
            raise RuntimeError('Owned activity readiness report exceeds bounds')
        for block in re.split(r'(?m)^\s*\* Hist ', report):
            header = block.split('\n', 1)[0]
            if (PACKAGE+'/.GeneratedWalletLauncher' in header and
                    re.search(r'(?:mState|state)=RESUMED\b', block) and
                    re.search(r'\bmHasWindowFocus=true\b', block)):
                return
        time.sleep(.2)
    raise RuntimeError('Owned emulator window did not become ready; no hierarchy requested')


def expect(text):
    result = subprocess.run([sys.executable, str(ROOT / 'tools/probe_enrolled_wallet_ui.py'),
                             '--serial', SERIAL, 'expect', text], capture_output=True,
                            text=True, timeout=30)
    if result.returncode:
        raise RuntimeError('Owned emulator UI assertion failed: ' + result.stderr[-1000:] + result.stdout[-1000:])


assert adb('emu', 'avd', 'name').decode().splitlines()[0] == AVD
assert adb('shell', 'getprop', 'ro.kernel.qemu').strip() == b'1'
assert adb('shell', 'getprop', 'ro.build.version.sdk').strip() == b'35'
assert b'uid=' in adb('shell', 'run-as', PACKAGE, 'id')
fixture = 'no_backup/docsafe-enrollment-v2-fixture-' + uuid.uuid4().hex
marker_path = fixture + '/owned-generated-marker'
marker = b'DocSafe generated compatibility preservation fixture\n'
state = {'serial': SERIAL, 'avd': AVD, 'package': PACKAGE, 'fixture': fixture,
         'marker_sha256': hashlib.sha256(marker).hexdigest(),
         'cleanup_required': False, 'scope': 'Actual Android emulator entry/refusal; no phone/auth/upload/security admission'}
manifest = EVIDENCE / 'docsafe-emulator-entry.json'
primary = None
try:
    launch()
    expect('No generated test wallet yet. Prepare an enrollment with the storage probe first.')
    adb('shell', 'run-as', PACKAGE, 'mkdir', fixture)  # No -p/overwrite; must be NEW.
    state['cleanup_required'] = True
    manifest.write_text(json.dumps(state, indent=2) + '\n')
    # Only generated fixed bytes; remote redirection has a generated hex path.
    adb('shell', f"run-as {PACKAGE} sh -c 'cat > {marker_path}'", input_bytes=marker)
    launch()
    expect('This wallet needs a compatible version of DocSafe. Your files have been kept.')
    assert adb('exec-out', 'run-as', PACKAGE, 'cat', marker_path) == marker
    state['cases'] = ['fresh empty entry', 'unsupported namespace refused', 'original marker unchanged']
except BaseException as error:
    primary = error
    state['failure'] = type(error).__name__ + ': ' + str(error)[-1500:]
finally:
    if state['cleanup_required']:
        try:
            # Remove only the exact fixture created above, after matching bytes;
            # rmdir refuses unexpected contents. Never recursive-reset app data.
            assert adb('exec-out', 'run-as', PACKAGE, 'cat', marker_path) == marker
            adb('shell', 'run-as', PACKAGE, 'rm', marker_path)
            adb('shell', 'run-as', PACKAGE, 'rmdir', fixture)
            state['cleanup_required'] = False
            launch()
            expect('No generated test wallet yet. Prepare an enrollment with the storage probe first.')
            state['restored_empty_entry'] = True
        except BaseException as error:
            state['cleanup_failure'] = type(error).__name__ + ': ' + str(error)[-1000:]
            primary = primary or error
    state['status'] = 'PASS' if primary is None else 'FAILED'
    manifest.write_text(json.dumps(state, indent=2) + '\n')
if primary is not None:
    raise primary
print('PASS_DOCSAFE_EMULATOR_ENTRY fresh/refusal/preservation/fixture-cleanup; emulator-5580 only')
