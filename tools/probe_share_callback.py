#!/usr/bin/env python3
"""Compile against installed Android SDK, execute exact callback with host shims."""
from pathlib import Path
import datetime
import os
import signal
from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated
from probe_sqlcipher_owned_emulator import ROOT, atomic_json


def main():
    lease = inherited_lease_fd()
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = ROOT / '.local/verification' / (f'share-callback-host-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    native = ROOT / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg'
    sources = [native / 'share/ExperimentalShareLease.java',
               native / 'share/ExperimentalShareReadCallback.java',
               native / 'view/ExperimentalPrivateViewBuffer.java']
    fixtures = sorted((ROOT / 'tools/share-proof/stubs').rglob('*.java')) + [
        ROOT / 'tools/share-proof/ShareReadCallbackProof.java']
    android = ROOT / '.toolchains/android-sdk/platforms/android-36/android.jar'
    inputs = sources + fixtures + [android, Path(__file__).resolve()]
    report = folder / 'report.json'
    state = {'status': 'PENDING', 'scope': 'Actual Android SDK-compiled proxy callback; public backend/Android parent shims',
             'actual_provider_buffer_and_app_admission': False,
             'inputs': {str(p.relative_to(ROOT)): sha(p) for p in inputs}, 'steps': []}
    atomic_json(report, state)
    java = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
    actual = folder / 'actual'; actual.mkdir(mode=0o700)
    shims = folder / 'shims'; shims.mkdir(mode=0o700)
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C', 'TMPDIR': str(folder),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        commands = [
            ('sdk-compile', [java / 'javac', '-J-Xmx96m', '--release', '17', '-Xlint:all',
                             '-cp', android, '-d', actual, *sources]),
            ('fixture-compile', [java / 'javac', '-J-Xmx64m', '--release', '17', '-Xlint:all',
                                 '-cp', actual, '-d', shims, *fixtures]),
            ('runtime', [java / 'java', '-Xmx64m', '-cp', os.pathsep.join(map(str, [shims, actual])),
                         'ShareReadCallbackProof']),
        ]
        for name, command in commands:
            log = folder / (name + '.log')
            with log.open('x') as output:
                code = run_leased_process([str(a) for a in command], cwd=folder, env=env,
                                          output=output, lease=lease, timeout=30)
            state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT))})
            if code:
                raise RuntimeError('Share callback check failed; see retained ' + name + ' log')
            if name == 'sdk-compile':
                state['actual_bytecode'] = {str(p.relative_to(ROOT)): sha(p) for p in actual.rglob('*.class')}
                atomic_json(report, state)
        if log.read_text().strip() != 'PASS_SHARE_READ_CALLBACK groups=16 actual_provider_buffer_and_app_admission=false':
            raise RuntimeError('Expected exact Share callback result missing')
        if any(sha(ROOT / name) != digest for section in ['inputs', 'actual_bytecode']
               for name, digest in state[section].items()):
            raise RuntimeError('Share callback input or actual bytecode changed during execution')
        if any((shims / name).exists() for name in ['dev', 'dev/docorg/docorg/share']):
            raise RuntimeError('Host fixtures unexpectedly shadow native code')
        state.update(status='PASS_SDK_CALLBACK_HOST_SHIMS_ONLY', groups=16,
                     anonymous_buffer_runtime='NOT_RUN; SDK compile only, callback uses public positional backend')
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        atomic_json(report, state); signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
