#!/usr/bin/env python3
"""Unlock only the existing generated credential on DocSafe's API35 AVD.

Not a phone, wallet, hardware-authentication test or credential reset. Never
prints secret arguments/output, and never retries an uncertain credential call.
"""
import json
import os
import re
import stat
import subprocess
import time
import xml.etree.ElementTree as ET

from probe_emulator_camera import ROOT, ADB, SERIAL, adb, guard


def private_call(*args):
    try:
        result = subprocess.run([str(ADB), '-s', SERIAL, *args],
                                capture_output=True, timeout=20)
    except Exception:
        raise RuntimeError('Generated credential operation unconfirmed; no retry/reset') from None
    if result.returncode:
        raise RuntimeError('Generated credential operation refused; no retry/reset')
    return result.stdout


def system_pin_window():
    guard()
    package = adb('shell', 'dumpsys', 'package', 'com.android.systemui')
    if not re.search(r'pkgFlags=\[[^\]]*\bSYSTEM\b', package):
        raise RuntimeError('SystemUI package not established; no input')
    uid = re.search(r'^package:com\.android\.systemui uid:(\d+)$',
                    adb('shell', 'cmd', 'package', 'list', 'packages', '-U', 'com.android.systemui'), re.M)
    window = adb('shell', 'dumpsys', 'window')
    focus = re.search(r'mCurrentFocus=Window\{([0-9a-f]+) u0 NotificationShade\}', window)
    if not uid or not focus:
        raise RuntimeError('SystemUI keyguard focus not established; no input')
    blocks = re.split(r'(?m)^\s*Window #\d+ ', adb('shell', 'dumpsys', 'window', 'windows'))
    owned = [block for block in blocks if block.startswith('Window{' + focus.group(1) + ' ')]
    if (len(owned) != 1 or 'package=com.android.systemui' not in owned[0]
            or not re.search(r'\bmOwnerUid=' + uid.group(1) + r'\b', owned[0])):
        raise RuntimeError('SystemUI window owner not established; no input')


def main():
    guard()
    policy = adb('shell', 'dumpsys', 'window', 'policy')
    if ('0=RUNNING_UNLOCKED' in adb('shell', 'dumpsys', 'user')
            and re.search(r'\bshowing=false\b', policy)):
        print('Owned generated emulator is already unlocked; no input.')
        return
    credential = ROOT / '.local/android-user/docsafe-generated-test-credential.json'
    descriptor = os.open(credential, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(descriptor) as stream:
        info = os.fstat(stream.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                or stat.S_IMODE(info.st_mode) != 0o600 or not 0 < info.st_size <= 4096):
            raise RuntimeError('Private generated fixture record not established')
        record = json.load(stream)
    if (record.get('serial') != SERIAL or record.get('avd') != 'docsafe-api35'
            or record.get('status') != 'ready'
            or record.get('scope') != 'generated credential; owned empty emulator only'
            or not isinstance(record.get('pin'), str) or not re.fullmatch(r'\d{6}', record['pin'])):
        raise RuntimeError('Generated fixture state requires reconciliation; no input')
    if '0=RUNNING_UNLOCKED' not in adb('shell', 'dumpsys', 'user'):
        response = private_call('shell', 'locksettings', 'verify', '--old', record['pin'])
        if b'verified' not in response.lower():
            raise RuntimeError('Generated fixture verification unconfirmed; no retry/reset')
    adb('shell', 'input', 'keyevent', '224')
    adb('shell', 'input', 'keyevent', '82')
    if re.search(r'\bshowing=false\b', adb('shell', 'dumpsys', 'window', 'policy')):
        print('Owned generated emulator unlocked; no PIN-field input needed.')
        return
    system_pin_window()
    path = f'/data/local/tmp/docsafe-generated-unlock-{os.getpid()}.xml'
    try:
        adb('shell', 'uiautomator', 'dump', '--compressed', path)
        raw = adb('exec-out', 'cat', path)
        if len(raw.encode()) > 524288:
            raise RuntimeError('SystemUI hierarchy exceeds bound; no input')
        fields = [node for node in ET.fromstring(raw).iter('node')
                  if node.get('package') == 'com.android.systemui'
                  and node.get('resource-id') == 'com.android.systemui:id/pinEntry']
        if len(fields) != 1 or fields[0].get('enabled') != 'true':
            raise RuntimeError('Exact generated PIN field not established; no input')
        bounds = list(map(int, re.findall(r'\d+', fields[0].get('bounds', ''))))
        if (len(bounds) != 4 or not 0 <= bounds[0] < bounds[2] <= 32768
                or not 0 <= bounds[1] < bounds[3] <= 32768):
            raise RuntimeError('Unsafe generated PIN field; no input')
    finally:
        adb('shell', 'rm', '-f', path)
    system_pin_window()
    adb('shell', 'input', 'tap', str((bounds[0] + bounds[2]) // 2), str((bounds[1] + bounds[3]) // 2))
    system_pin_window()
    private_call('shell', 'input', 'text', record['pin'])
    record.clear()
    adb('shell', 'input', 'keyevent', '66')
    for _ in range(40):
        if re.search(r'\bshowing=false\b', adb('shell', 'dumpsys', 'window', 'policy')):
            if '0=RUNNING_UNLOCKED' not in adb('shell', 'dumpsys', 'user'):
                raise RuntimeError('Generated CE state unconfirmed')
            print('Owned generated-test emulator unlocked; value/output suppressed. Hardware auth NOT_TESTED.')
            return
        time.sleep(.25)
    raise RuntimeError('Generated fixture did not unlock; no retry/reset')


if __name__ == '__main__':
    main()
