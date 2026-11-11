#!/usr/bin/env python3
"""Actual metadata policy with public fake rows; no Android provider claim."""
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
    folder = ROOT / '.local/verification' / (f'source-metadata-host-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    source = ROOT / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/source/ExperimentalSourceMetadata.java'
    test = ROOT / 'tools/source-proof/SourceMetadataProof.java'
    files = [source, test]
    state = {'status': 'PENDING', 'scope': 'Actual policy / fake rows, not Android IPC/intake',
             'sources': {str(p.relative_to(ROOT)): sha(p) for p in files}, 'steps': []}
    report = folder / 'report.json'
    atomic_json(report, state)
    java = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C', 'TMPDIR': str(folder),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        classes = folder / 'classes'; classes.mkdir(mode=0o700)
        for name, args in [('compile', [java / 'javac', '-encoding', 'UTF-8', '-d', classes, *files]),
                           ('runtime', [java / 'java', '-cp', classes, 'SourceMetadataProof'])]:
            log = folder / (name + '.log')
            with log.open('x') as output:
                code = run_leased_process([str(a) for a in args], cwd=folder, env=env,
                                          output=output, lease=lease, timeout=30)
            state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT))})
            if code: raise RuntimeError('Metadata policy proof failed; see retained log')
        if 'PASS_SOURCE_METADATA_POLICY groups=10 android_provider_and_intake=false' not in log.read_text():
            raise RuntimeError('Expected metadata policy result missing')
        if any(sha(ROOT / name) != digest for name, digest in state['sources'].items()):
            raise RuntimeError('Metadata proof inputs changed')
        state.update(status='PASS_POLICY_ONLY', groups=10)
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        atomic_json(report, state); signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__': main()
