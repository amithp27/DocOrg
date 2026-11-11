#!/usr/bin/env python3
"""Actual compiled original bridge/capability, generated host files and shims.

Run a current Android debug build first. No shim is packaged into an APK.
No phone, hardware authentication, real provider or production admission.
"""
from pathlib import Path
import datetime
import os
import shutil
import signal

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated
from probe_sqlcipher_owned_emulator import ROOT, atomic_json


def main():
    lease = inherited_lease_fd()
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = ROOT / '.local/verification' / (f'original-target-channel-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    native = ROOT / 'apps/docorg/android/app/src/debug'
    compiled = ROOT / 'apps/docorg/build/app/tmp/kotlin-classes/debug/dev/docorg/docorg'
    names = ['ExperimentalOriginalTargetBridge', 'ExperimentalLocalDocumentCapability']
    inputs = [native / 'kotlin/dev/docorg/docorg' / (name + '.kt') for name in names]
    staged = folder / 'compiled/dev/docorg/docorg'
    staged.mkdir(parents=True, mode=0o700)
    bytecode = []
    for name, source in zip(names, inputs):
        files = sorted(compiled.glob(name + '*.class'))
        if not files or not (compiled / (name + '.class')).is_file():
            raise RuntimeError('Build current Android debug bytecode before this proof')
        for file in files:
            if file.stat().st_mtime_ns < source.stat().st_mtime_ns:
                raise RuntimeError('Stale native bytecode; build debug before this proof')
            shutil.copyfile(file, staged / file.name)
        bytecode.extend(files)
    stubs = {}
    for lane in ['archive-channel-proof', 'recovery-channel-proof', 'original-target-proof']:
        base = ROOT / 'tools' / lane / 'stubs'
        stubs.update({file.relative_to(base): file for file in base.rglob('*.java')})
    java_sources = list(stubs.values()) + [
        native / 'java/dev/docorg/docorg' / name for name in [
            'storage/ExperimentalRecoveryKitFile.java',
            'storage/ExperimentalRecoveryKitInput.java',
            'storage/ExperimentalPlaintextDocumentFile.java',
            'storage/ExperimentalOriginalTargetTokens.java',
            'storage/ExperimentalOriginalFileHint.java',
            'storage/ExperimentalJoinedInvalidation.java',
            'source/ExperimentalDetachedSourceCleanup.java',
        ]
    ] + [ROOT / 'tools/original-target-proof/OriginalTargetChannelProof.java']
    stdlibs = list((ROOT / '.toolchains/gradle-cache/caches/modules-2/files-2.1/'
                   'org.jetbrains.kotlin/kotlin-stdlib/2.4.0').glob('*/*.jar'))
    if len(stdlibs) != 1:
        raise RuntimeError('Expected pinned existing Kotlin runtime unavailable')
    stdlib = stdlibs[0]
    files = inputs + java_sources + bytecode + [stdlib, Path(__file__).resolve()]
    state = {'status': 'PENDING', 'scope': 'Actual compiled bridge / host Android, presence, provider, codec shims',
             'device_admission': False, 'source_class_freshness': 'mtime plus retained hashes; not compiler attestation',
             'inputs': {str(file.relative_to(ROOT)): sha(file) for file in files}, 'steps': []}
    state['copied_bytecode'] = {
        str((staged / file.name).relative_to(ROOT)): sha(staged / file.name)
        for file in bytecode
    }
    report = folder / 'report.json'
    atomic_json(report, state)
    java = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C', 'TMPDIR': str(folder),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    classes = folder / 'classes'; classes.mkdir(mode=0o700)
    data = folder / 'data'; data.mkdir(mode=0o700)
    failed_data = folder / 'failed-close-data'; failed_data.mkdir(mode=0o700)
    classpath = os.pathsep.join(map(str, [folder / 'compiled', stdlib]))
    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        if any(sha(staged / file.name) != state['inputs'][str(file.relative_to(ROOT))]
               for file in bytecode):
            raise RuntimeError('Copied native bytecode differs from recorded build output')
        commands = [
            ('compile', [java / 'javac', '-J-Xmx96m', '-Xlint:all', '-cp', classpath,
                         '-d', classes, *java_sources]),
            ('runtime', [java / 'java', '-Xmx96m', '-cp', os.pathsep.join([str(classes), classpath]),
                         'OriginalTargetChannelProof', data]),
            ('retained-failure', [java / 'java', '-Xmx96m', '-cp', os.pathsep.join([str(classes), classpath]),
                                  'OriginalTargetChannelProof', failed_data, 'failed-close']),
        ]
        for name, command in commands:
            log = folder / (name + '.log')
            with log.open('x') as output:
                code = run_leased_process([str(a) for a in command], cwd=folder, env=env,
                                          output=output, lease=lease, timeout=60)
            state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT))})
            if code:
                raise RuntimeError('Original target proof failed; see retained ' + name + ' log')
            expected = {
                'runtime': ('PASS_ORIGINAL_TARGET_CHANNEL cases=20 scope=compiled-bridge-host-shims '
                            'device_admission=false'),
                'retained-failure': ('PASS_ORIGINAL_TARGET_RETAINED_FAILURE cases=1 pending_owner=true '
                                     'release=disposable-process-exit device_admission=false'),
            }.get(name)
            if expected is not None and log.read_text().strip() != expected:
                raise RuntimeError('Expected exact compiled-bridge result missing for ' + name)
        if any(sha(ROOT / name) != digest for name, digest in state['inputs'].items()):
            raise RuntimeError('Native proof input changed during execution')
        if any(sha(ROOT / name) != digest for name, digest in state['copied_bytecode'].items()):
            raise RuntimeError('Copied native bytecode changed during execution')
        state.update(status='PASS_HOST_SHIMS_ONLY', cases=21,
                     retained_failure_scope='Intentional unresolved owner; separate disposable JVM exit joined, not a close acknowledgment')
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        atomic_json(report, state)
        signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
