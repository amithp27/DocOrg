#!/usr/bin/env python3
"""Generated provider/helper checks on the owned DocSafe API35 emulator only.

Run under its lifetime resource lock. No wallet/hardware/phone, real files,
resets, permissions, or failed-fixture deletion/retry. Keyboard activation is
deliberate: pointer input did not activate the native test control.
"""
import argparse
import fcntl
import json
import os
import re
import time
import xml.etree.ElementTree as ET
from datetime import datetime, timezone

from probe_emulator_camera import ROOT, PACKAGE, adb, ready, focused, nodes, label

PROBE = '.OriginalDestinationProbeActivity'
PICKER_PACKAGE = 'com.android.documentsui'
PICKER = PICKER_PACKAGE + '/.picker.PickActivity'
UI_PATH = f'/data/local/tmp/docsafe-generated-destination-{os.getpid()}.xml'
NAME = re.compile(r'docsafe-generated-original-[0-9a-f-]{36}\.bin')


def picker_focused():
    report = adb('shell', 'dumpsys', 'activity', '-p', PICKER_PACKAGE, 'activities')
    if len(report) > 1048576:
        raise RuntimeError('Picker report exceeds bound')
    return any(PICKER in block.split('\n', 1)[0]
               and 'state=RESUMED' in block and 'mHasWindowFocus=true' in block
               for block in re.split(r'(?m)^\s*\* Hist ', report))


def picker_controls():
    if not picker_focused():
        return []
    package = adb('shell', 'dumpsys', 'package', PICKER_PACKAGE)
    if not re.search(r'pkgFlags=\[[^\]]*\bSYSTEM\b', package):
        raise RuntimeError('Picker is not a system package')
    try:
        adb('shell', 'uiautomator', 'dump', '--compressed', UI_PATH)
        raw = adb('exec-out', 'cat', UI_PATH)
        if len(raw.encode()) > 524288 or not picker_focused():
            raise RuntimeError('Picker changed or hierarchy exceeds bound')
        return [node for node in ET.fromstring(raw).iter('node')
                if node.get('package') == PICKER_PACKAGE]
    finally:
        adb('shell', 'rm', '-f', UI_PATH)


def generated_name(items):
    names = [node.get('text', '') for node in items
             if node.get('resource-id') == 'android:id/title'
             and node.get('class') == 'android.widget.EditText']
    if len(names) != 1 or not NAME.fullmatch(names[0]):
        raise RuntimeError('Generated fixture name not established')
    if not any(node.get('resource-id') == PICKER_PACKAGE + ':id/breadcrumb_text'
               and node.get('text') == 'Downloads' for node in items):
        raise RuntimeError('Expected local Downloads destination is not shown')
    return names[0]


def activate(get_controls, predicate, focus_guard):
    deadline, tabs = time.monotonic() + 30, 0
    while time.monotonic() < deadline:
        matches = [node for node in get_controls() if predicate(node)
                   and node.get('enabled') == 'true']
        if not matches or not focus_guard():
            time.sleep(.25)
            continue
        if len(matches) != 1:
            raise RuntimeError('Exact control not established; no input')
        if matches[0].get('focused') == 'true':
            adb('shell', 'input', 'keyevent', '66')
            return
        if tabs >= 12:
            break
        adb('shell', 'input', 'keyevent', '61')
        tabs += 1
    raise RuntimeError('Keyboard control focus not established; no activation')


def fixtures():
    output = adb('shell', 'find', '/sdcard/Download', '-maxdepth', '1', '-type', 'f',
                 '-name', "'docsafe-generated-original-*'")
    return set(output.splitlines()) if output else set()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['save', 'cancel'])
    args = parser.parse_args()
    ready()
    if fixtures():
        raise RuntimeError('Earlier generated destination remains; reconcile before a new run')
    attempts = ROOT / '.local/verification/original-destination-attempts'
    attempts.mkdir(mode=0o700, exist_ok=True)
    previous = list(attempts.glob('*.json'))
    if len(previous) > 512:
        raise RuntimeError('Attempt inventory requires review; no automatic eviction')
    for path in previous:
        if path.is_symlink() or path.stat().st_size > 65536:
            raise RuntimeError('Previous attempt needs reconciliation; no input')
        prior = json.loads(path.read_text())
        if (not isinstance(prior, dict) or prior.get('schema') != 1
                or prior.get('serial') != 'emulator-5580' or prior.get('avd') != 'docsafe-api35'
                or prior.get('status') not in {'RUNNING', 'PASS', 'FAIL'}
                or type(prior.get('cleanup_required')) is not bool):
            raise RuntimeError('Unknown previous attempt state; no input')
        if prior['cleanup_required'] and prior.get('operator_reconciled') is not True:
            raise RuntimeError('Earlier attempt remains uncertain; explicitly reconcile it first')
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    report = attempts / f'{stamp}-{args.mode}-{os.getpid()}.json'
    state = {'schema': 1, 'status': 'RUNNING', 'serial': 'emulator-5580', 'avd': 'docsafe-api35',
             'mode': args.mode, 'scope': 'generated provider/helper; hardware auth NOT_TESTED',
             'input': 'verified keyboard focus/Enter', 'cleanup_required': True}
    with report.open('x') as output:
        output.write(json.dumps(state, indent=2) + '\n')
    try:
        adb('shell', 'am', 'start', '-W', '-f', '0x10008000', '-n', PACKAGE + '/' + PROBE,
            '--ez', 'runGenerated', 'true')
        activate(lambda: nodes(PROBE), lambda n: label(n) == 'CREATE GENERATED DESTINATION',
                 lambda: focused(PROBE))
        deadline = time.monotonic() + 15
        while not picker_focused() and time.monotonic() < deadline:
            time.sleep(.25)
        original_name = generated_name(picker_controls())
        state['fixture_name'] = original_name
        report.write_text(json.dumps(state, indent=2) + '\n')
        if args.mode == 'save':
            def saving_controls():
                values = picker_controls()
                if generated_name(values) != original_name:
                    raise RuntimeError('Generated name changed')
                return values
            activate(saving_controls,
                     lambda n: n.get('resource-id') == 'android:id/button1' and label(n) == 'SAVE',
                     picker_focused)
        else:
            for _ in range(2):
                if not picker_focused():
                    break
                if generated_name(picker_controls()) != original_name:
                    raise RuntimeError('Generated cancellation scope changed')
                adb('shell', 'input', 'keyevent', '4')
                time.sleep(.25)
        deadline, result = time.monotonic() + 45, None
        while time.monotonic() < deadline:
            result = next((label(n) for n in nodes(PROBE)
                           if label(n).startswith(('PASS:', 'CANCELLED:', 'INCONCLUSIVE:'))), None)
            if result:
                break
            time.sleep(.25)
        expected = 'PASS:' if args.mode == 'save' else 'CANCELLED:'
        state['result'] = result
        state['remaining_generated_fixtures'] = sorted(fixtures())
        if result is None or not result.startswith(expected) or state['remaining_generated_fixtures']:
            raise RuntimeError('Component result/fixture cleanup did not pass')
        state.update(status='PASS', cleanup_required=False)
        print(f'PASS generated destination {args.mode}: {result}', flush=True)
    except Exception as error:
        state.update(status='FAIL', failure=type(error).__name__)
        raise
    finally:
        report.write_text(json.dumps(state, indent=2) + '\n')
        print('Evidence:', report.relative_to(ROOT), flush=True)


if __name__ == '__main__':
    with (ROOT / '.local/verification/docsafe-emulator-camera.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        main()
