#!/usr/bin/env python3
"""Read-only generated-fixture history diagnostic; 300s MEASUREMENT ONLY.
Run in PRIMARY through resource_job.py. Never changes the original combined gate.
--self-test covers metadata refusals and owned-child observer-failure cleanup.
--capture-umask-checks runs only the small Dart capture test under022 and077.
STRICT SAME SOURCE ONLY: baseline/candidate comparison is unsupported. Generation
source hashes must equal current files; after production changes create a fresh
fixture. No candidate-revision bypass exists. Original combined FAIL is preserved.
"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import signal
import subprocess
import sys
import time
from resource_job import inherited_lease_fd

ROOT = Path(__file__).resolve().parents[1]
MARKER = 'DOCSAFE_GENERATED_TEST_ONLY_ROOT_V1'
DEADLINE = 300

def sha(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(65536), b''):
            digest.update(chunk)
    return digest.hexdigest()

def exact(path, kind):
    if path.is_symlink() or path.absolute() != path.resolve() or not getattr(path, 'is_'+kind)():
        raise ValueError('Noncanonical fixture path: '+str(path))
    if path.stat().st_uid != os.getuid():
        raise ValueError('Fixture is not owned by current user')

def validate(folder):
    exact(folder, 'dir')
    if folder.stat().st_mode & 0o777 != 0o700:
        raise ValueError('Fixture requires0700')
    for name in ['TEST-ONLY.marker', 'TEST-ONLY.root', 'TEST-ONLY.enrollment', 'creation-complete.json']:
        path = folder/name
        exact(path, 'file')
        if path.stat().st_mode & 0o777 != 0o600:
            raise ValueError('Fixture metadata requires0600')
    marker = json.loads((folder/'TEST-ONLY.marker').read_text())
    receipt = json.loads((folder/'creation-complete.json').read_text())
    for record in (marker, receipt):
        if record['marker'] != MARKER or record['source'] != str(folder):
            raise ValueError('Missing generated-test-only marker/exact source')
    if receipt['phase'] != 'creation_complete_before_full_history' or receipt['count'] != 10000:
        raise ValueError('Only completed10000 import fixtures supported')
    required = {'TEST-ONLY.root', 'TEST-ONLY.enrollment', 'TEST-ONLY.marker',
        'creation-inputs.json', 'imports.jsonl', 'plaintext-manifest.json',
        'immutable-manifest.json', 'store/head.enc'}
    if set(receipt['hashes']) != required:
        raise ValueError('Incomplete creation receipt')
    for name, digest in receipt['hashes'].items():
        path = folder/name
        exact(path, 'file')
        if sha(path) != digest:
            raise ValueError('Creation artifact changed: '+name)
    if (folder/'TEST-ONLY.root').stat().st_size != 32 or (folder/'TEST-ONLY.enrollment').stat().st_size != 223:
        raise ValueError('Test root/enrollment length')
    inputs = json.loads((folder/'creation-inputs.json').read_text())
    if 'tools/check_native_history_diagnostic.py' not in inputs['inputs']:
        raise ValueError('Generation receipt does not bind diagnostic runner')
    if inputs['repository'] != str(ROOT):
        raise ValueError('Fixture belongs to another repository path')
    for name, digest in inputs['inputs'].items():
        path = ROOT/name
        if path.resolve().is_relative_to(ROOT) is False or sha(path) != digest:
            raise ValueError('Creation source differs: '+name)
    manifest = json.loads((folder/'plaintext-manifest.json').read_text())
    ledger = [json.loads(line) for line in (folder/'imports.jsonl').read_text().splitlines()]
    if len(ledger) != 10000 or len(manifest) != 10000:
        raise ValueError('Incomplete ledger')
    for i, row in enumerate(ledger):
        entry = manifest[row['document_id']]
        if row['index'] != i or entry['index'] != i or entry['sha256'] != row['plaintext_sha256'] or entry['bytes'] != row['bytes']:
            raise ValueError('Ledger/manifest mismatch')
    # Freeze every canonical ciphertext, including head, for before/after oracle.
    exact(folder/'store', 'dir')
    files = list((folder/'store').iterdir())
    for path in files:
        exact(path, 'file')
    actual = {str(p.relative_to(folder)): sha(p) for p in files}
    expected = json.loads((folder/'immutable-manifest.json').read_text())
    if any(actual.get('store/'+name) != digest for name, digest in expected.items()):
        raise ValueError('Installed immutable differs from creation manifest')
    return actual, inputs

def self_test():
    import tempfile
    # Missing marker and path alias must refuse without touching a real fixture.
    with tempfile.TemporaryDirectory(prefix='docsafe-history-check-') as temp:
        folder = Path(temp)
        try:
            validate(folder)
        except (ValueError, FileNotFoundError):
            pass
        else:
            raise AssertionError('Missing marker accepted')
        link = folder/'alias'
        link.symlink_to(folder, target_is_directory=True)
        try:
            validate(link)
        except ValueError:
            pass
        else:
            raise AssertionError('Symlink accepted')
    # Small synthetic metadata fixture; does not represent encrypted-wallet proof.
    with tempfile.TemporaryDirectory(prefix='docsafe-history-positive-') as temp:
        folder = Path(temp).resolve()
        (folder/'store').mkdir()
        (folder/'store/head.enc').write_bytes(b'generated-test-head')
        (folder/'TEST-ONLY.root').write_bytes(bytes(32))
        (folder/'TEST-ONLY.enrollment').write_bytes(bytes(223))
        (folder/'TEST-ONLY.marker').write_text(json.dumps({'marker': MARKER, 'source': str(folder)}))
        (folder/'creation-inputs.json').write_text(json.dumps({'repository': str(ROOT), 'inputs': {'tools/check_native_history_diagnostic.py': sha(Path(__file__).resolve())}}))
        manifest = {}
        with (folder/'imports.jsonl').open('w') as ledger:
            for i in range(10000):
                identity = format(i, '032x')
                manifest[identity] = {'index': i, 'sha256': 'test-only', 'bytes': 0}
                ledger.write(json.dumps({'document_id': identity, 'index': i,
                    'plaintext_sha256': 'test-only', 'bytes': 0})+'\n')
        (folder/'plaintext-manifest.json').write_text(json.dumps(manifest))
        (folder/'immutable-manifest.json').write_text('{}')
        names = ['TEST-ONLY.root', 'TEST-ONLY.enrollment', 'TEST-ONLY.marker',
            'creation-inputs.json', 'imports.jsonl', 'plaintext-manifest.json',
            'immutable-manifest.json', 'store/head.enc']
        receipt = {'marker': MARKER, 'source': str(folder), 'count': 10000,
            'phase': 'creation_complete_before_full_history',
            'hashes': {name: sha(folder/name) for name in names}}
        (folder/'creation-complete.json').write_text(json.dumps(receipt))
        original, _ = validate(folder)
        assert original == validate(folder)[0]
        (folder/'TEST-ONLY.marker').write_text('{}')
        try:
            validate(folder)
        except (ValueError, KeyError):
            pass
        else:
            raise AssertionError('Malformed marker accepted')
    print('PASS synthetic metadata readback and refusal cases; no encrypted-history claim')
    return 0

def members(group):
    result = subprocess.run(['/bin/ps', '-axo', 'pid=,pgid=,rss=,%cpu=,comm='], capture_output=True, text=True, timeout=5)
    if result.returncode:
        raise RuntimeError('Cannot observe owned group')
    return [line.split(None, 4) for line in result.stdout.splitlines()
        if len(line.split(None, 4)) == 5 and line.split(None, 4)[1] == str(group)]

def shutdown_owned(active, group, report, observe=members, grace=5):
    """Captured session leader/PGID only. Observation never gates shutdown."""
    errors = []
    def send(sig):
        try:
            os.killpg(group, sig)
        except ProcessLookupError:
            pass
        except Exception as error:
            errors.append('signal '+str(sig)+': '+str(error))
    # Always attempt TERM on our session, even when ps or sampling failed.
    send(signal.SIGTERM)
    try:
        active.wait(timeout=grace)
    except subprocess.TimeoutExpired:
        pass
    except Exception as error:
        errors.append('initial reap: '+str(error))
    try:
        remaining = observe(group)
    except Exception as error:
        errors.append('observe before kill: '+str(error))
        remaining = None
    if remaining is None or remaining:
        send(signal.SIGKILL)
    try:
        report['reaped_exit'] = active.wait(timeout=grace)
        report['direct_child_reaped'] = True
    except Exception as error:
        errors.append('final reap: '+str(error))
        report['direct_child_reaped'] = False
    # Descendants can briefly remain while the kernel reaps them; bounded proof.
    until = time.monotonic()+grace
    closed = False
    while True:
        try:
            closed = not observe(group)
        except Exception as error:
            errors.append('final observation: '+str(error))
            break
        if closed or time.monotonic() >= until:
            break
        time.sleep(.1)
    report['group_closed'] = closed and report['direct_child_reaped']
    if errors:
        report['shutdown_errors'] = errors
    if not report['group_closed']:
        report['status'] = 'BLOCKED_SHUTDOWN_UNVERIFIED'

def cleanup_self_test():
    # Real disposable, idle child; fake ps failures exercise the leak boundary.
    for failure in [RuntimeError('injected ps failure'),
                    subprocess.TimeoutExpired('injected ps', .01)]:
        child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)'], start_new_session=True)
        state = {'pgid': child.pid}
        def unavailable(_):
            raise failure
        try:
            shutdown_owned(child, child.pid, state, observe=unavailable, grace=.25)
            assert child.poll() is not None, state
            assert state['direct_child_reaped'], state
            assert state['status'] == 'BLOCKED_SHUTDOWN_UNVERIFIED', state
            # Independent signal-zero oracle: the actual owned session is gone.
            try:
                os.killpg(child.pid, 0)
            except ProcessLookupError:
                pass
            else:
                raise AssertionError('Owned test process group survived')
            # This JSON is the same outer-report-compatible terminal evidence.
            assert json.loads(json.dumps(state))['group_closed'] is False
        finally:
            try: os.killpg(child.pid, signal.SIGKILL)
            except ProcessLookupError: pass
            child.wait(timeout=5)
    print('PASS owned idle-child ps-failure/timeout cleanup; absence remains unverified in injected observer')

def capture_umask_checks():
    lease = inherited_lease_fd()
    for mask in ['022', '077']:
        command = ['/bin/sh', '-c', 'umask "$1"; shift; exec "$@"',
            'history-capture-check', mask, str(ROOT/'tools/dartw'), 'test',
            'test/experimental_paged_history_diagnostic_test.dart', '--concurrency=1',
            '--plain-name', 'generated fixture capture and readback rejects non-owned path']
        child = subprocess.Popen(command, cwd=ROOT/'packages/vault_crypto',
            pass_fds=(lease,), start_new_session=True)
        state = {'umask': mask, 'pgid': child.pid}
        try:
            state['exit'] = child.wait(timeout=120)
        finally:
            shutdown_owned(child, child.pid, state)
            print(json.dumps(state), flush=True)
        if state.get('exit') != 0 or not state['group_closed']:
            return 1
    return 0

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('fixture', nargs='?', type=Path)
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--capture-umask-checks', action='store_true')
    args = parser.parse_args()
    os.umask(0o077)
    if args.self_test:
        cleanup_self_test()
        return self_test()
    if args.capture_umask_checks:
        return capture_umask_checks()
    if args.fixture is None:
        parser.error('exact completed generated fixture required')
    lease = inherited_lease_fd()
    before, inputs = validate(args.fixture)
    folder = ROOT/'.local/verification'/('native-history-diagnostic-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    folder.mkdir(mode=0o700)
    report = {'status': 'RUNNING_MEASUREMENT_ONLY', 'fixture': str(args.fixture),
        'head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
        'generation_inputs': inputs, 'current_input_hashes': {name: sha(ROOT/name) for name in inputs['inputs']},
        'current_diagnostic_runner_sha256': sha(Path(__file__).resolve()),
        'revision_contract': 'STRICT_SAME_SOURCE_ONLY; no candidate mode or comparison; fresh fixture required after source changes',
        'platform': platform.platform(), 'python': platform.python_version(),
        'workers': 1, 'deadline_seconds': DEADLINE, 'baseline': 'none',
        'warmup': 'none; one fresh reader, OS caches uncontrolled',
        'repetitions': 1, 'comparison': 'none; no speedup/statistical significance claim',
        'combined_gate_override': False, 'physical_io': 'NOT_MEASURED'}
    active = None
    group = None
    started = time.monotonic()
    try:
        command = ['/usr/bin/time', '-l', str(ROOT/'tools/dartw'), 'test',
            'test/experimental_paged_history_diagnostic_test.dart', '--concurrency=1', '--reporter=expanded']
        report['command'] = command
        env = dict(os.environ, DOCSAFE_HISTORY_FIXTURE=str(args.fixture), DOCSAFE_HISTORY_OUTPUT=str(folder), DOCSAFE_HISTORY_VALIDATED=MARKER)
        with (folder/'stdout.log').open('w') as out, (folder/'stderr.log').open('w') as err, (folder/'resources.jsonl').open('w') as resources:
            active = subprocess.Popen(command, cwd=ROOT/'packages/vault_crypto', env=env,
                stdout=out, stderr=err, pass_fds=(lease,), start_new_session=True)
            group = active.pid
            report['pgid'] = group
            while active.poll() is None:
                if time.monotonic()-started >= DEADLINE:
                    raise TimeoutError('300s measurement-only deadline; original combined gate unchanged')
                resources.write(json.dumps({'elapsed_s': time.monotonic()-started,
                    'processes': members(active.pid), 'measurement': 'sampled RSS KiB/CPU percent, not exact peaks'})+'\n')
                resources.flush()
                time.sleep(.25)
            report['exit'] = active.wait()
            report['status'] = 'PASS_DIAGNOSTIC_ONLY' if report['exit'] == 0 else 'FAIL_DIAGNOSTIC_ONLY'
    except Exception as error:
        report.update(status='FAIL_DIAGNOSTIC_ONLY', error=str(error))
    finally:
        if active is not None:
            try:
                shutdown_owned(active, group, report)
            except Exception as error:
                # Last-resort shutdown is independent of all observers/reporting.
                try: os.killpg(group, signal.SIGKILL)
                except ProcessLookupError: pass
                except Exception: pass
                try: active.wait(timeout=5)
                except Exception: pass
                report.update(status='BLOCKED_SHUTDOWN_UNVERIFIED', group_closed=False,
                    cleanup_error=str(error))
        shutdown_blocked = report['status'] == 'BLOCKED_SHUTDOWN_UNVERIFIED'
        report['elapsed_seconds'] = time.monotonic()-started
        try:
            after, current = validate(args.fixture)
            report['fixture_unchanged'] = before == after
            report['source_unchanged'] = inputs == current
            if not report['fixture_unchanged'] or not report['source_unchanged']:
                report['status'] = 'FAIL_SOURCE_OR_FIXTURE_CHANGED'
        except Exception as error:
            report.update(status='FAIL_SOURCE_OR_FIXTURE_CHANGED', final_validation_error=str(error))
        if shutdown_blocked:
            report['status'] = 'BLOCKED_SHUTDOWN_UNVERIFIED'
        (folder/'report.json').write_text(json.dumps(report, indent=2)+'\n')
        print(report['status'], folder)
    return 0 if report['status'] == 'PASS_DIAGNOSTIC_ONLY' else 1

if __name__ == '__main__':
    raise SystemExit(main())
