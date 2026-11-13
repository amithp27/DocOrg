#!/usr/bin/env python3
"""CameraX component checks on the isolated DocSafe virtual-camera AVD only.

No wallet, authentication, selected user files, production admission, phone or
other project's emulator. Preserves the original camera permission. A failing
test is never a pass; generated enrollment reservations remain untouched.
"""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ADB = ROOT / '.toolchains/android-sdk/platform-tools/adb'
SERIAL, PACKAGE = 'emulator-5580', 'dev.docorg.docorg'
AVD = os.environ.get('DOCSAFE_TEST_AVD', 'docsafe-api35')
if AVD != 'docsafe-api35' and not re.fullmatch(r'docsafe-workflow-[0-9a-f]{16}', AVD):
    raise RuntimeError('Unknown AVD owner')
PROBE, CAMERA = '.EmulatorCaptureProbeActivity', '.ExperimentalCaptureActivity'
UI_PATH = f'/data/local/tmp/docsafe-virtual-camera-{os.getpid()}.xml'


def adb(*args):
    return subprocess.check_output([str(ADB), '-s', SERIAL, *args],
                                   text=True, timeout=25).strip()


def guard():
    if (adb('emu', 'avd', 'name').splitlines()[0] != AVD
            or adb('shell', 'getprop', 'ro.kernel.qemu') != '1'
            or adb('shell', 'getprop', 'ro.build.version.sdk') != '35'):
        raise RuntimeError('Refuse any device except the owned API35 DocSafe emulator')


def ready():
    guard()
    if '0=RUNNING_UNLOCKED' not in adb('shell', 'dumpsys', 'user'):
        raise RuntimeError('Owned emulator user storage is locked; no test mutation')
    policy = adb('shell', 'dumpsys', 'window', 'policy')
    if not re.search(r'\bshowing=false\b', policy):
        raise RuntimeError('Owned emulator keyguard is showing/unknown; no test mutation')


def permission():
    public = adb('shell', 'dumpsys', 'package', PACKAGE)
    if len(public) > 1048576:
        raise RuntimeError('Package report exceeds bound')
    matches = re.findall(r'^\s*android\.permission\.CAMERA: granted=(true|false)\b',
                         public, re.MULTILINE)
    if len(matches) == 1:
        return 'granted' if matches[0] == 'true' else 'denied'
    # Fresh installs may not yet have a runtime-override entry. Query the
    # package service for user0 instead of inferring a grant from its absence.
    answer = adb('shell', 'dumpsys', 'package', 'check-permission',
                 'android.permission.CAMERA', PACKAGE, '0')
    diagnostic = {'matching_runtime_entries': matches, 'service_result': answer[:200],
                  'camera_lines': [line.strip() for line in public.splitlines()
                                   if 'android.permission.CAMERA' in line]}
    (ROOT / '.local/verification/camera-permission-query.json').write_text(
        json.dumps(diagnostic, indent=2) + '\n')
    if answer not in {'0', '-1'}:
        raise RuntimeError('Unknown camera permission state; no mutation')
    return 'granted' if answer == '0' else 'denied'


def focused(component):
    report = adb('shell', 'dumpsys', 'activity', '-p', PACKAGE, 'activities')
    if len(report) > 1048576:
        raise RuntimeError('Activity report exceeds bound')
    return any(PACKAGE + '/' + component in block.split('\n', 1)[0]
               and re.search(r'(?:mState|state)=RESUMED\b', block)
               and re.search(r'\bmHasWindowFocus=true\b', block)
               for block in re.split(r'(?m)^\s*\* Hist ', report))


def nodes(component):
    # Do not inspect permission/credential dialogs, launchers or other apps.
    if not focused(component):
        return []
    try:
        adb('shell', 'uiautomator', 'dump', '--compressed', UI_PATH)
        raw = adb('exec-out', 'cat', UI_PATH)
        if len(raw.encode()) > 524288:
            raise RuntimeError('UI dump exceeds bound')
        if not focused(component):
            return []
        return [n for n in ET.fromstring(raw).iter('node')
                if n.get('package') == PACKAGE]
    finally:
        adb('shell', 'rm', '-f', UI_PATH)


def label(node):
    return node.get('content-desc') or node.get('text') or ''


def wait_nodes(component, predicate, seconds=45):
    deadline = time.monotonic() + seconds
    last = []
    while time.monotonic() < deadline:
        owned = nodes(component)
        if owned:
            last = [label(n)[:180] for n in owned if label(n)]
        if owned and predicate(owned):
            return owned
        time.sleep(0.25)
    raise RuntimeError('Owned camera UI/result expectation timed out: ' + repr(last))


def tap(component, text):
    owned = wait_nodes(component, lambda items: any(
        label(n) == text and n.get('clickable') == 'true' and n.get('enabled') == 'true'
        for n in items))
    matches = [n for n in owned if label(n) == text and n.get('clickable') == 'true'
               and n.get('enabled') == 'true']
    if len(matches) != 1:
        raise RuntimeError('No unique owned camera control')
    bounds = list(map(int, re.findall(r'\d+', matches[0].get('bounds', ''))))
    if len(bounds) != 4 or any(b > 32768 for b in bounds) or not focused(component):
        raise RuntimeError('Unsafe camera target; no input sent')
    adb('shell', 'input', 'tap', str((bounds[0] + bounds[2]) // 2),
        str((bounds[1] + bounds[3]) // 2))


def user_permission_flags():
    line = re.search(r'android\.permission\.CAMERA: granted=\w+, flags=\[([^]]*)\]',
                     adb('shell', 'dumpsys', 'package', PACKAGE))
    if line is None:
        public = adb('shell', 'dumpsys', 'package', PACKAGE)
        if permission() == 'denied' and 'android.permission.CAMERA' in public and 'runtime permissions:' in public:
            return set()  # No per-permission runtime override exists on this fresh owned install.
        raise RuntimeError('Unknown camera flags; no permission mutation')
    return {flag for flag in ('USER_SET', 'USER_FIXED') if flag in line[1]}


def permission_dialog_action(allow):
    # Only the isolated emulator's system permission dialog, before any shutter tap.
    deadline = time.monotonic() + 25
    while time.monotonic() < deadline:
        guard()
        window = adb('shell', 'dumpsys', 'window')
        if re.search(r'mCurrentFocus=.*(?:com\.android|com\.google\.android)\.permissioncontroller', window):
            adb('shell', 'uiautomator', 'dump', '--compressed', UI_PATH)
            tree = ET.fromstring(adb('exec-out', 'cat', UI_PATH))
            suffix = '/permission_allow_foreground_only_button' if allow else '/permission_deny_button'
            matches = [n for n in tree.iter('node')
                       if n.get('resource-id', '').endswith(suffix)
                       and n.get('enabled') == 'true' and n.get('clickable') == 'true']
            if len(matches) != 1:
                # Window focus can precede the dialog's first accessibility tree.
                # Preserve only system permission controls, then await that tree.
                diagnostic = [{'id': n.get('resource-id'), 'text': n.get('text'),
                               'clickable': n.get('clickable'), 'enabled': n.get('enabled')}
                              for n in tree.iter('node') if 'permissioncontroller' in n.get('package', '')]
                (ROOT / '.local/verification/camera-permission-controls.json').write_text(
                    json.dumps(diagnostic[:40], indent=2) + '\n')
                time.sleep(.2)
                continue
            bounds = list(map(int, re.findall(r'\d+', matches[0].get('bounds', ''))))
            if len(bounds) != 4:
                raise RuntimeError('Unknown system permission bounds')
            adb('shell', 'input', 'tap', str((bounds[0] + bounds[2]) // 2),
                str((bounds[1] + bounds[3]) // 2))
            return
        time.sleep(.2)
    raise RuntimeError('Camera permission did not appear automatically')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['permission', 'capture', 'cancel', 'denied'])
    args = parser.parse_args()
    ready()
    for mode in ('permission', 'denied', 'cancel', 'capture'):
        previous = ROOT / f'.local/verification/docsafe-emulator-camera-{mode}.json'
        if previous.exists() and json.loads(previous.read_text()).get('permission_restore_required'):
            raise RuntimeError('Prior camera permission restoration pending; preserve evidence')
    report = ROOT / f'.local/verification/docsafe-emulator-camera-{args.mode}.json'
    prior = permission()
    prior_flags = user_permission_flags()
    if prior not in {'granted', 'denied'}:
        raise RuntimeError('Unknown permission state; no mutation')
    state = {'serial': SERIAL, 'avd': AVD, 'mode': args.mode,
             'status': 'RUNNING', 'original_permission': prior,
             'permission_restore_required': True,
             'scope': 'virtual CameraX component; no wallet/hardware acceptance'}
    report.write_text(json.dumps(state, indent=2) + '\n')
    try:
        adb('shell', 'pm', 'revoke' if args.mode in {'permission', 'denied'} else 'grant',
            PACKAGE, 'android.permission.CAMERA')
        if args.mode in {'permission', 'denied'}:
            adb('shell', 'pm', 'clear-permission-flags', PACKAGE,
                'android.permission.CAMERA', 'user-set', 'user-fixed')
        # Permission revocation kills the process. Start a fresh TEST activity
        # task, not Android's saved camera task with an expired reservation.
        # This does not clear app storage or any enrollment bytes.
        adb('shell', 'am', 'start', '-W', '-f', '0x10008000', '-n', PACKAGE + '/' + PROBE)
        print('Started owned camera component', flush=True)
        if args.mode in {'permission', 'denied'}:
            permission_dialog_action(allow=args.mode == 'permission')
            state['automatic_permission_prompt_without_shutter_tap'] = True
        if args.mode == 'denied':
            wait_nodes(CAMERA, lambda items: any(
                label(n).startswith('Allow camera access') for n in items))
            owned = nodes(CAMERA)
            assert any(label(n) == 'Capture' and n.get('enabled') == 'false' for n in owned)
            state['denial_no_reprompt_and_shutter_disabled'] = True
        else:
            wait_nodes(CAMERA, lambda items: any(
                label(n) == 'Capture a clear, well-lit document' for n in items))
        print('Owned camera ready for ' + args.mode, flush=True)
        tap(CAMERA, 'Capture' if args.mode in {'capture', 'permission'} else 'Cancel')
        print('Sent owned camera action', flush=True)
        expected = 'PASS_CAMERA_CAPTURE ' if args.mode in {'capture', 'permission'} else 'PASS_CAMERA_CANCELLED '
        owned = wait_nodes(PROBE, lambda items: any(
            label(n).startswith(('PASS_CAMERA_', 'FAIL_CAMERA_')) for n in items))
        results = [label(n) for n in owned if label(n).startswith(('PASS_CAMERA_', 'FAIL_CAMERA_'))]
        if len(results) != 1 or not results[0].startswith(expected):
            raise RuntimeError('Camera component did not pass: ' + repr(results))
        state.update(status='PASS', result=results[0])
    except Exception as error:
        state.update(status='FAILED', failure=type(error).__name__)
        for component in (CAMERA, PROBE):
            owned = nodes(component)
            if owned:
                state['last_owned_labels'] = [label(n)[:180] for n in owned if label(n)]
        # Restricted to this app's test/camera activities; no credential hierarchy.
        public = adb('shell', 'dumpsys', 'activity', '-p', PACKAGE, 'activities')
        state['activity_state'] = [line.strip()[:240] for line in public.splitlines()
                                   if any(term in line for term in (
                                       'mResumedActivity:', 'mState=', 'mHasWindowFocus=',
                                       '.ExperimentalCaptureActivity', '.EmulatorCaptureProbeActivity'))][:30]
        raise
    finally:
        try:
            guard()
            adb('shell', 'pm', 'grant' if prior == 'granted' else 'revoke',
                PACKAGE, 'android.permission.CAMERA')
            for flag in ('USER_SET', 'USER_FIXED'):
                adb('shell', 'pm', 'set-permission-flags' if flag in prior_flags else 'clear-permission-flags',
                    PACKAGE, 'android.permission.CAMERA', flag.lower().replace('_', '-'))
            restored = permission()
            if restored != prior:
                raise RuntimeError('Camera permission restoration not confirmed')
            if user_permission_flags() != prior_flags:
                raise RuntimeError('Camera user-flag restoration not confirmed')
            state['permission_restore_required'] = False
        finally:
            report.write_text(json.dumps(state, indent=2) + '\n')
    print('PASS', args.mode, 'virtual camera; original permission restored')


if __name__ == '__main__':
    with (ROOT / '.local/verification/docsafe-emulator-camera.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        main()
