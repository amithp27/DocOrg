#!/usr/bin/env python3
"""Actual generated-source cleanup failure across Activities on DocSafe's AVD.
Creates/removes one exact empty test marker directory; never clears app storage,
repairs a namespace, deletes an unknown file or invokes vault authentication.
"""
import fcntl
import json
import re
import time
import uuid

from probe_emulator_camera import ROOT, PACKAGE, adb, ready, label, wait_nodes

ACTIVITY = '.CatalogBridgeProbeActivity'
REPORT = ROOT / '.local/verification/docsafe-emulator-detached-source.json'


def generated():
    names = adb('exec-out', 'run-as', PACKAGE, 'ls', 'no_backup').splitlines()
    if any(name.startswith('run-as:') for name in names):
        raise RuntimeError('Owned app storage unavailable; no fixture mutation')
    if len(names) > 512:
        raise RuntimeError('Owned test namespace scan bound')
    selected = {name for name in names if re.fullmatch(r'docsafe-generated-source-[0-9a-f]{32}', name)}
    if any(name.startswith('docsafe-generated-source-') and name not in selected for name in names):
        raise RuntimeError('Unknown generated namespace; preserve it')
    return selected


def start(mode, expected):
    adb('shell', 'am', 'start', '-W', '-f', '0x10008000', '-n', PACKAGE+'/'+ACTIVITY,
        '--ez', 'runSynthetic', 'true', '--es', 'mode', mode)
    owned = wait_nodes(ACTIVITY, lambda items: any(
        label(n).startswith(('READY:', 'BLOCKED:', 'PASS:', 'FAIL:')) for n in items), seconds=60)
    verdicts = [label(n) for n in owned if label(n).startswith(('READY:', 'BLOCKED:', 'PASS:', 'FAIL:'))]
    if len(verdicts) != 1 or not verdicts[0].startswith(expected):
        raise RuntimeError('Generated cleanup expectation failed: '+repr(verdicts))
    return verdicts[0]


def main():
    ready()
    if REPORT.exists() and json.loads(REPORT.read_text()).get('marker_cleanup_required'):
        raise RuntimeError('Prior exact test marker requires reconciliation; no new fixture')
    baseline = generated()
    state = {'status': 'RUNNING', 'serial': 'emulator-5580', 'avd': 'docsafe-api35',
             'baseline': sorted(baseline), 'marker_cleanup_required': False,
             'scope': 'unopened generated source/actual directory cleanup fault; no provider/root acceptance'}

    def save():
        REPORT.write_text(json.dumps(state, indent=2)+'\n')

    save()
    try:
        state['prepare'] = start('source_detach_prepare', 'READY:')
        process = adb('shell', 'pidof', PACKAGE)
        state['process'] = process
        save()
        added = generated()-baseline
        if len(added) != 1:
            raise RuntimeError('No unique newly generated source fixture')
        fixture = added.pop()
        marker = 'no_backup/'+fixture+'/cleanup-test-blocker-'+uuid.uuid4().hex
        state.update(fixture=fixture, marker=marker, marker_cleanup_required=True)
        save()  # Reserve before mutation; uncertain creation never gets guessed.
        adb('shell', 'run-as', PACKAGE, 'mkdir', marker)
        state['blocked'] = start('source_detach_retry', 'BLOCKED:')
        save()
        if adb('shell', 'pidof', PACKAGE) != process:
            raise RuntimeError('Process changed; retained owner evidence inconclusive')
        if generated() != baseline | {fixture}:
            raise RuntimeError('New admission occurred while cleanup failed')
        # Distinguish early Activity-overlap admission denial from an actual
        # native cleanup attempt: the helper unlinks its known input first,
        # then refuses to remove our nonempty fixture directory.
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            contents = adb('exec-out', 'run-as', PACKAGE, 'ls', 'no_backup/'+fixture).splitlines()
            if contents == [marker.rsplit('/', 1)[1]]:
                break
            time.sleep(.2)
        else:
            raise RuntimeError('Native destruction cleanup not observed; marker retained')
        state['detached_blocked'] = start('source_detach_retry', 'BLOCKED:')
        save()
        if adb('shell', 'pidof', PACKAGE) != process:
            raise RuntimeError('Process changed during detached retry')
        # Only this exact marker created above; rmdir refuses nonempty/replaced
        # files and never recurses. Native ownership removes its own fixture.
        adb('shell', 'run-as', PACKAGE, 'rmdir', marker)
        state['marker_cleanup_required'] = False
        save()
        state['retry'] = start('source_detach_retry', 'PASS:')
        if adb('shell', 'pidof', PACKAGE) != process:
            raise RuntimeError('Process changed; retry evidence inconclusive')
        if generated() != baseline:
            raise RuntimeError('Native source fixture remains; preserve evidence')
        state.update(status='PASS', same_process=True,
                     native_fixture_cleanup_verified=True)
    except Exception as error:
        state.update(status='FAILED', failure=type(error).__name__)
        raise
    finally:
        save()
    print('PASS same-process native detached-source fault, blocked admission and exact retry; marker removed')


if __name__ == '__main__':
    with (ROOT / '.local/verification/docsafe-emulator-camera.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        main()
