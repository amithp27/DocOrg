#!/usr/bin/env python3
"""Finite native-filesystem sequential enrolled append scale gate. Run IN PRIMARY under resource_job.py.
Actual10000serial publicimports; TESTrootcustody/lease,notController/UI/index/nativeadmission acceptance.
"""
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import signal
import subprocess
import time
from resource_job import inherited_lease_fd

ROOT = Path(__file__).resolve().parents[1]
DEADLINE = 900

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    os.umask(0o077)
    lease = inherited_lease_fd()
    # One group for compiler, Dart worker and its JVM descendants, owned by runner.
    started = time.monotonic()
    folder = ROOT / '.local/verification' / ('native-append-scale-' + datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    folder.mkdir(mode=0o700)
    import shutil
    available = shutil.disk_usage(folder).free
    if available <= 2 * 1024**3:
        raise SystemExit('BLOCKED: native append fixture requires >2GiB host space')
    package = ROOT / 'packages/vault_crypto'
    classes = folder / 'classes'
    classes.mkdir()
    java = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home/bin'
    sources = sorted([*package.joinpath('lib').rglob('*.dart'), *ROOT.joinpath('packages/vault_core/lib').rglob('*.dart'),
        package/'test/experimental_paged_native_append_test.dart', package/'test/experimental_paged_history_diagnostic_test.dart', package/'test/support/paged_snapshot_fixture.dart', package/'test/support/paged_enrollment_fixture.dart', package/'test/support/enrollment_memory_port.dart', package/'test/experimental_append_import_test.dart', package/'test/experimental_paged_append_test.dart', package/'test/experimental_paged_document_import_test.dart', package/'test/experimental_verified_stream_replay_test.dart', package/'test/experimental_paged_native_longevity_test.dart',
        package/'test/experimental_isolated_restore_host_test.dart', package/'test/experimental_paged_assets_test.dart',
        ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
        ROOT/'tools/storage-proof/CatalogPublicationWorker.java', ROOT/'tools/check_native_history_diagnostic.py', ROOT/'pubspec.lock', Path(__file__).resolve()])
    state = {'status': 'RUNNING', 'scope': __doc__, 'command': __import__('sys').argv,
        'cwd': str(ROOT), 'head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
        'environment': {'platform': platform.platform(), 'python': platform.python_version(), 'workers': 1,
            'baseline': 'none', 'OS_cache': 'uncontrolled; cold means fresh worker/session'},
        'inputs': {str(p.relative_to(ROOT)): sha(p) for p in sources}, 'steps': [],
        'deadline_seconds': DEADLINE, 'initial_host_available_bytes': available, 'artifact_budget_bytes': 1024**3, 'resources': 'time -l logs + sampled process-group RSS; no hardware I/O attribution'}
    (folder/'creation-inputs.json').write_text(json.dumps({'repository': str(ROOT), 'head': state['head'], 'inputs': state['inputs']}, indent=2)+'\n')
    active = None
    def run(label, command, env=None):
        nonlocal active
        with (folder/(label+'.stdout.log')).open('w') as stdout, (folder/(label+'.stderr.log')).open('w') as stderr:
            active = subprocess.Popen(list(map(str, command)), cwd=package, env=env,
                stdout=stdout, stderr=stderr, pass_fds=(lease,), start_new_session=True)
            group = active.pid
            record = {'label': label, 'command': list(map(str, command)), 'pid': active.pid, 'pgid': group}
            state['steps'].append(record)
            with (folder/(label+'.resources.jsonl')).open('w') as resources:
                while active.poll() is None:
                    if time.monotonic() - started > DEADLINE:
                        record['timeout'] = True
                        raise TimeoutError('900s total gate deadline')
                    observed = subprocess.run(['/bin/ps', '-axo', 'pid=,pgid=,rss=,%cpu=,comm='], text=True, capture_output=True, timeout=5)
                    owned = []
                    if observed.returncode == 0:
                        for line in observed.stdout.splitlines():
                            fields = line.split(None, 4)
                            if len(fields) == 5 and fields[1] == str(group):
                                owned.append({'pid': int(fields[0]), 'rss_kib': int(fields[2]), 'cpu_percent': float(fields[3]), 'command': fields[4]})
                    resources.write(json.dumps({'elapsed_s': time.monotonic()-started, 'processes': owned,
                        'measurement': 'sampled, not exact peak; empty/unavailable is UNMEASURED'})+'\n')
                    resources.flush()
                    time.sleep(.25)
            record['exit'] = active.wait()
            # Observe group membership after the direct child exits. A leaked JVM
            # is a failed gate even when the Dart parent returned zero.
            remaining = subprocess.run(['/bin/ps', '-axo', 'pid=,pgid='], text=True, capture_output=True, timeout=5)
            if remaining.returncode != 0:
                raise RuntimeError('Cannot verify owned process-group closeout')
            members = [line.split()[0] for line in remaining.stdout.splitlines()
                       if len(line.split()) == 2 and line.split()[1] == str(group)]
            record['remaining_group_pids'] = members
            if members:
                raise RuntimeError('Owned process-group descendants remained after child exit')
            record['group_closed'] = True
            active = None
            if record['exit']:
                raise RuntimeError(label+' exit '+str(record['exit']))
    try:
        run('java-version', [java/'java', '--version'])
        run('dart-version', [ROOT/'tools/dartw', '--version'])
        state['tool_versions'] = {label: (folder/(label+'.stdout.log')).read_text().strip() for label in ['java-version','dart-version']}
        run('compile', [java/'javac', '-J-Xmx96m', '-d', classes,
            ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
            ROOT/'tools/storage-proof/CatalogPublicationWorker.java'])
        run('analyze', [ROOT/'tools/dartw', 'analyze', 'test/experimental_paged_native_append_test.dart'])
        env = dict(os.environ, DOCSAFE_NATIVE_APPEND='true', DOCSAFE_NATIVE_APPEND_EVIDENCE=str(folder), DOCSAFE_NATIVE_APPEND_CLASSES=str(classes),
            DOCSAFE_NATIVE_APPEND_JAVA=str(java/'java'))
        run('native', ['/usr/bin/time', '-l', ROOT/'tools/dartw',
            'test', '--concurrency=1', '--reporter=expanded', 'test/experimental_paged_native_append_test.dart'], env)
        result = json.loads((folder/'result.json').read_text())
        if result['status'] != 'PASS_NATIVE_SEQUENTIAL_APPEND_COMPONENT_ONLY':
            raise RuntimeError('Component result not PASS')
        state['result'] = result
        state['status'] = 'PASS_NATIVE_SEQUENTIAL_APPEND_COMPONENT_ONLY'
    except Exception as error:
        state['status'] = 'FAIL'
        state['error'] = str(error)
    finally:
        if active is not None:
            # Only the group created above, never a shared shell or unrelated PID.
            group = active.pid
            try: os.killpg(group, signal.SIGTERM)
            except ProcessLookupError: pass
            until = time.monotonic() + 5
            while time.monotonic() < until:
                try: os.killpg(group, 0)
                except ProcessLookupError: break
                time.sleep(.1)
            else:
                try: os.killpg(group, signal.SIGKILL)
                except ProcessLookupError: pass
            active.wait(timeout=5)
            probe = subprocess.run(['/bin/ps', '-axo', 'pid=,pgid='], text=True, capture_output=True, timeout=5)
            state['cleanup_group_closed'] = probe.returncode == 0 and not any(
                len(line.split()) == 2 and line.split()[1] == str(group) for line in probe.stdout.splitlines())
            if not state['cleanup_group_closed']:
                state['status'] = 'BLOCKED_OWNED_PROCESS_SHUTDOWN_UNVERIFIED'
        state['elapsed_seconds'] = time.monotonic()-started
        state['source_unchanged'] = state['inputs'] == {str(p.relative_to(ROOT)): sha(p) for p in sources}
        if not state['source_unchanged']: state['status'] = 'FAIL_SOURCE_CHANGED'
        (folder/'report.json').write_text(json.dumps(state, indent=2)+'\n')
        print(state['status'], folder, flush=True)
    return 0 if state['status'] == 'PASS_NATIVE_SEQUENTIAL_APPEND_COMPONENT_ONLY' else 1

if __name__ == '__main__':
    raise SystemExit(main())
