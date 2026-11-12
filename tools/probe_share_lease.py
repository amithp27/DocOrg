#!/usr/bin/env python3
"""Bounded share ownership/time/range policy only; no Android/URI grants."""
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
    folder = ROOT / '.local/verification' / (f'share-lease-host-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    files = [ROOT / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/share/ExperimentalShareLease.java',
             ROOT / 'tools/share-proof/ShareLeaseProof.java', Path(__file__).resolve()]
    state = {'status': 'PENDING', 'scope': 'Actual share policy, public clock/owner fixtures only',
             'provider_and_app_admission': False,
             'inputs': {str(p.relative_to(ROOT)): sha(p) for p in files}, 'steps': []}
    report = folder / 'report.json'; atomic_json(report, state)
    java = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C', 'TMPDIR': str(folder),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        classes = folder / 'classes'; classes.mkdir(mode=0o700)
        for name, command in [
            ('compile', [java / 'javac', '-J-Xmx64m', '-Xlint:all', '-d', classes, *files[:2]]),
            ('runtime', [java / 'java', '-Xmx64m', '-cp', classes, 'ShareLeaseProof']),
        ]:
            log = folder / (name + '.log')
            with log.open('x') as output:
                code = run_leased_process([str(a) for a in command], cwd=folder, env=env,
                                          output=output, lease=lease, timeout=30)
            state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT))})
            if code:
                raise RuntimeError('Share policy check failed; see retained ' + name + ' log')
        if log.read_text().strip() != 'PASS_SHARE_LEASE_POLICY groups=21 provider_and_app_admission=false':
            raise RuntimeError('Expected exact share policy result missing')
        if any(sha(ROOT / name) != digest for name, digest in state['inputs'].items()):
            raise RuntimeError('Share policy input changed during execution')
        state.update(status='PASS_POLICY_ONLY', groups=21)
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        atomic_json(report, state); signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
