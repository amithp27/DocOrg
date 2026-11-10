#!/usr/bin/env python3
"""Bounded manual driver for the debug generated-data wallet only.

Requires an explicit device serial and the owned debug-activity marker. Never
selects another app's fields, dumps credential UI, authenticates, or clears app
storage. Android authentication is completed only by the user. One driver at a
time; installed target must be enrolled_wallet_main.dart. Nonzero exit is not a
pass and should stop the calling test packet.
"""
import argparse
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ADB = ROOT / '.toolchains/android-sdk/platform-tools/adb'
PACKAGE = 'dev.docorg.docorg'
TMP = '/data/local/tmp/docsafe-wallet-ui.xml'
ACTIONS = {'Unlock', 'Document', 'Lock', 'Sort documents', 'Newest first',
           'Oldest first', 'Save', 'Back', 'Delete', 'Cancel', 'User', 'View'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', required=True)
    parser.add_argument('action', choices=['inspect', 'tap', 'tap-generated',
                                          'field', 'input', 'clear', 'expect', 'absent'])
    parser.add_argument('value', nargs='?')
    args = parser.parse_args()
    if not re.fullmatch(r'[A-Za-z0-9_.:-]{1,96}', args.serial):
        parser.error('Invalid explicit device serial')

    def adb(*command):
        return subprocess.check_output([str(ADB), '-s', args.serial, *command],
                                       text=True, timeout=25).strip()

    # Check only this package's activity state BEFORE asking accessibility for
    # a hierarchy. A resumed activity may still have lost focus to Android's
    # authentication UI; never inspect or interact with that prompt.
    report = adb('shell', 'dumpsys', 'activity', '-p', PACKAGE, 'activities')
    if len(report) > 1048576:
        raise RuntimeError('Owned activity report exceeds bound')
    valid = False
    for block in re.split(r'(?m)^\s*\* Hist ', report):
        header = block.split('\n', 1)[0]
        if any(component in header for component in (
                PACKAGE+'/.CatalogBridgeProbeActivity', PACKAGE+'/.GeneratedWalletLauncher')):
            valid = bool(re.search(r'(?:mState|state)=RESUMED\b', block)) and bool(
                re.search(r'\bmHasWindowFocus=true\b', block))
            if valid:
                break
    if not valid:
        raise RuntimeError('Owned debug activity is not resumed and focused; no hierarchy requested')

    try:
        adb('shell', 'uiautomator', 'dump', '--compressed', TMP)
        raw = adb('exec-out', 'cat', TMP)
        if len(raw.encode('utf-8')) > 524288:
            raise RuntimeError('UI dump exceeds bound')
        owned = [node for node in ET.fromstring(raw).iter('node')
                 if node.get('package') == PACKAGE]
    finally:
        adb('shell', 'rm', '-f', TMP)

    def label(node):
        return node.get('text') or node.get('content-desc') or ''

    if not owned:
        raise RuntimeError('Owned debug wallet is not foreground; no action sent')

    def tap(node):
        bounds = list(map(int, re.findall(r'\d+', node.get('bounds', ''))))
        if len(bounds) != 4 or any(value > 32768 for value in bounds):
            raise RuntimeError('Invalid owned UI bounds')
        adb('shell', 'input', 'tap', str((bounds[0]+bounds[2])//2),
            str((bounds[1]+bounds[3])//2))

    action, value = args.action, args.value
    if action == 'inspect':
        for node in owned:
            if label(node):
                print(repr(label(node)[:180]), node.get('bounds'),
                      'clickable='+str(node.get('clickable')))
    elif action in ('tap', 'tap-generated'):
        if action == 'tap' and value not in ACTIONS:
            parser.error('Only named debug-wallet controls are allowed')
        if action == 'tap-generated' and not (value or '').startswith('Generated '):
            parser.error('Generated document prefix required')
        matches = [node for node in owned if
                   label(node) == value or (action == 'tap-generated' and label(node).startswith(value))]
        if len(matches) != 1:
            raise RuntimeError('No unique owned UI target; no action sent')
        tap(matches[0])
        print('Tapped owned debug control')
    elif action in ('expect', 'absent'):
        if not value:
            parser.error('An explicit expected label is required')
        found = any(label(node).startswith(value) for node in owned)
        if found != (action == 'expect'):
            raise RuntimeError('Owned UI expectation failed')
        print('PASS', action, repr(value))
    else:
        fields = [node for node in owned if node.get('class') == 'android.widget.EditText'
                  and (action == 'field' or node.get('focused') == 'true')]
        if len(fields) != 1:
            raise RuntimeError('No unique owned field; no input sent')
        if action == 'field':
            tap(fields[0])
        elif action == 'input':
            if not re.fullmatch(r'[A-Za-z0-9 _-]{1,80}', value or '') or not (
                    value.startswith('Generated ') or value in ('missing', 'S24', 'generated')):
                parser.error('Fixed synthetic input only')
            adb('shell', 'input', 'text', value.replace(' ', '%s'))
        else:
            count = len(fields[0].get('text', ''))
            if count > 256:
                raise RuntimeError('Owned field exceeds clear bound')
            adb('shell', 'input', 'keyevent', 'KEYCODE_MOVE_END', *(['KEYCODE_DEL']*count))
        print('Completed owned synthetic-field action')


if __name__ == '__main__':
    main()
