#!/usr/bin/env python3
"""Generated developer keys only: explicit orphan repair and Home cancellation.
Requires the root/catalog developer APK. Never approves authentication.
"""
import argparse
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADB = ROOT / '.toolchains/android-sdk/platform-tools/adb'
PACKAGE = 'dev.docorg.docorg'
ACTIVITY = PACKAGE + '/.CatalogBridgeProbeActivity'

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', required=True)
    args = parser.parse_args()
    def adb(*command):
        return subprocess.run([str(ADB), '-s', args.serial, *command], check=True,
            capture_output=True, text=True, timeout=30).stdout.strip()
    def start(mode):
        adb('shell', 'am', 'start', '-S', '-n', ACTIVITY, '--ez', 'runSynthetic', 'true', '--es', 'mode', mode)
    def wait(marker):
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            process = subprocess.run([str(ADB), '-s', args.serial, 'shell', 'pidof', PACKAGE], capture_output=True, text=True, timeout=10)
            pids = process.stdout.split()
            if pids:
                logs = adb('logcat', '-d', '--pid='+pids[0], '-s', 'DocSafeRootProbe:I', 'DocSafeCatalogBridge:I', 'flutter:I', '*:S')
                if 'FAIL_ROOT_CLEANUP' in logs or 'failed=true' in logs:
                    raise RuntimeError('Synthetic key cleanup failed; preserve diagnostic state')
                if marker in logs:
                    return logs
            time.sleep(.25)
        raise TimeoutError('Synthetic stage not reached: '+marker)
    def repair(expect_zero=False):
        start('repair')
        logs = wait('PASS_SYNTHETIC_KEY_REPAIR')
        match = re.search(r'SYNTHETIC_REPAIR removed=(\d+) failed=false', logs)
        if not match:
            raise RuntimeError('Missing native repair result')
        removed = int(match.group(1))
        if expect_zero and removed != 0:
            raise RuntimeError('Expected no leftover synthetic aliases')
        print('PASS: bounded synthetic repair, removed='+str(removed), flush=True)
    previous = adb('shell', 'settings', 'get', 'global', 'stay_on_while_plugged_in')
    try:
        adb('shell', 'settings', 'put', 'global', 'stay_on_while_plugged_in', '2')
        repair()
        repair(expect_zero=True)
        # User must not approve this request: actual Home/background must cancel.
        start('protected')
        wait('POLICY auth=true')
        time.sleep(.3)
        adb('shell', 'input', 'keyevent', 'KEYCODE_HOME')
        adb('shell', 'am', 'start', '--activity-reorder-to-front', '--activity-single-top', '-n', ACTIVITY)
        logs = wait('Synthetic catalog probe failure: cancelled')
        if 'PASS_PROTECTED_ROOT' in logs:
            raise RuntimeError('Backgrounded root request unexpectedly succeeded')
        print('PASS: native pending root request cancelled by Home; no protected-root success.', flush=True)
        # A clean repair here checks native cancellation left no test alias.
        repair(expect_zero=True)
    finally:
        if previous == 'null':
            adb('shell', 'settings', 'delete', 'global', 'stay_on_while_plugged_in')
        else:
            adb('shell', 'settings', 'put', 'global', 'stay_on_while_plugged_in', previous)
        if adb('shell', 'settings', 'get', 'global', 'stay_on_while_plugged_in') != previous:
            raise RuntimeError('Original plugged-in wake setting was not restored')
        print('Restored captured plugged-in wake setting.', flush=True)

if __name__ == '__main__':
    main()
