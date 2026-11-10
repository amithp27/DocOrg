#!/usr/bin/env python3
"""Force-stop ONLY DocSafe debug synthetic publication fixtures at eight points.

Requires an explicitly connected authorized phone and the current debug APK.
No documents, credentials, broad logcat dump, app-data clearing or network calls.
"""
from pathlib import Path
import argparse
import subprocess
import time

ROOT = Path(__file__).resolve().parent.parent
ADB = ROOT / '.toolchains/android-sdk/platform-tools/adb'
PACKAGE = 'dev.docorg.docorg'
ACTIVITY = PACKAGE + '/.StorageCoordinatorProbeActivity'
STEPS = ('object_created', 'object_chunk', 'object_synced', 'object_closed',
         'object_directory_synced', 'head_synced', 'head_renamed', 'head_directory_synced')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', required=True)
    args = parser.parse_args()

    def adb(*command):
        return subprocess.run([str(ADB), '-s', args.serial, *command], check=True,
                              capture_output=True, text=True, timeout=20).stdout

    def wait_result(expected, seconds=15):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            try:
                pids = adb('shell', 'pidof', PACKAGE).strip().split()
            except subprocess.CalledProcessError as error:
                if error.returncode != 1:
                    raise
                pids = []
            if not pids:
                time.sleep(0.25)
                continue
            pid = pids[0]
            output = adb('logcat', '-d', '--pid=' + pid, '-s', 'DocSafeStorageProof:I', '*:S')
            if 'INCONCLUSIVE:' in output:
                raise RuntimeError('Synthetic device proof failed; inspect DocSafeStorageProof diagnostics')
            if expected in output:
                return
            time.sleep(0.25)
        raise TimeoutError('Synthetic device proof did not reach ' + expected)

    for step in STEPS:
        adb('shell', 'am', 'start', '-S', '-n', ACTIVITY, '--es', 'crashStep', step)
        wait_result('READY: ' + step)
        adb('shell', 'am', 'force-stop', PACKAGE)
        adb('shell', 'am', 'start', '-n', ACTIVITY, '--ez', 'checkCrash', 'true')
        wait_result('PASS: process-death recovery at ' + step)
        print('PASS: Android process-death publication/recovery at ' + step, flush=True)
    print('PASS: 8 controlled process-stop points. Not power-loss, real encryption or production acceptance.')


if __name__ == '__main__':
    main()
