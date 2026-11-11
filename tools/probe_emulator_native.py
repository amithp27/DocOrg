#!/usr/bin/env python3
"""Run existing generated native source/view component probes on DocSafe's AVD.
No wallet/authentication bypass, external inputs, data reset or phone access.
"""
import argparse
import fcntl
import json

from probe_emulator_camera import ROOT, PACKAGE, adb, guard, label, wait_nodes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['source', 'view'])
    mode = parser.parse_args().mode
    guard()
    component = '.SourceReaderProbeActivity' if mode == 'source' else '.PrivateViewProbeActivity'
    state = {'mode': mode, 'serial': 'emulator-5580', 'status': 'RUNNING',
             'scope': 'generated native component; no wallet/hardware/provider admission'}
    report = ROOT / f'.local/verification/docsafe-emulator-native-{mode}.json'
    report.write_text(json.dumps(state, indent=2) + '\n')
    try:
        args = ['shell', 'am', 'start', '-W', '-f', '0x10008000', '-n', PACKAGE + '/' + component]
        if mode == 'source':
            args += ['--ez', 'runGenerated', 'true']
        adb(*args)
        owned = wait_nodes(component, lambda items: any(
            label(n).startswith(('PASS:', 'INCONCLUSIVE:')) for n in items), seconds=60)
        results = [label(n) for n in owned if label(n).startswith(('PASS:', 'INCONCLUSIVE:'))]
        if len(results) != 1 or not results[0].startswith('PASS:'):
            raise RuntimeError('Native component refused or failed: ' + repr(results))
        state.update(status='PASS', result=results[0])
    except Exception as error:
        state.update(status='FAILED', failure=type(error).__name__)
        raise
    finally:
        report.write_text(json.dumps(state, indent=2) + '\n')
    print('PASS isolated emulator native', mode)


if __name__ == '__main__':
    with (ROOT / '.local/verification/docsafe-emulator-camera.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        main()
