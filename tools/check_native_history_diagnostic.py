#!/usr/bin/env python3
"""Read-only generated-fixture history diagnostic; 300s MEASUREMENT ONLY.
Run in PRIMARY through resource_job.py. Never changes the original combined gate.
--self-test validates path/marker refusals without Dart/JVM/large fixture creation.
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
import time
from resource_job import inherited_lease_fd

ROOT = Path(__file__).resolve().parents[1]
MARKER = 'DOCSAFE_GENERATED_TEST_ONLY_ROOT_V1'
DEADLINE = 300

def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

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
        (folder/'creation-inputs.json').write_text(json.dumps({'repository': str(ROOT), 'inputs': {}}))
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

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('fixture', nargs='?', type=Path)
    parser.add_argument('--self-test', action='store_true')
    args = parser.parse_args()
    os.umask(0o077)
    if args.self_test:
        return self_test()
    if args.fixture is None:
        parser.error('exact completed generated fixture required')
    lease = inherited_lease_fd()
    before, inputs = validate(args.fixture)
    folder = ROOT/'.local/verification'/('native-history-diagnostic-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    folder.mkdir(mode=0o700)
    report = {'status': 'RUNNING_MEASUREMENT_ONLY', 'fixture': str(args.fixture),
        'head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
        'inputs': inputs, 'platform': platform.platform(), 'python': platform.python_version(),
        'workers': 1, 'deadline_seconds': DEADLINE, 'baseline': 'none',
        'warmup': 'none; one fresh reader, OS caches uncontrolled',
        'repetitions': 1, 'comparison': 'none; no speedup/statistical significance claim',
        'combined_gate_override': False, 'physical_io': 'NOT_MEASURED'}
    active = None
    started = time.monotonic()
    def members(group):
        result = subprocess.run(['/bin/ps', '-axo', 'pid=,pgid=,rss=,%cpu=,comm='], capture_output=True, text=True, timeout=5)
        if result.returncode:
            raise RuntimeError('Cannot observe owned group')
        return [line.split(None, 4) for line in result.stdout.splitlines()
            if len(line.split(None, 4)) == 5 and line.split(None, 4)[1] == str(group)]
    try:
        command = ['/usr/bin/time', '-l', str(ROOT/'tools/dartw'), 'test',
            'test/experimental_paged_history_diagnostic_test.dart', '--concurrency=1', '--reporter=expanded']
        report['command'] = command
        env = dict(os.environ, DOCSAFE_HISTORY_FIXTURE=str(args.fixture), DOCSAFE_HISTORY_OUTPUT=str(folder), DOCSAFE_HISTORY_VALIDATED=MARKER)
        with (folder/'stdout.log').open('w') as out, (folder/'stderr.log').open('w') as err, (folder/'resources.jsonl').open('w') as resources:
            active = subprocess.Popen(command, cwd=ROOT/'packages/vault_crypto', env=env,
                stdout=out, stderr=err, pass_fds=(lease,), start_new_session=True)
            report['pgid'] = active.pid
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
            group = active.pid
            if members(group):
                try: os.killpg(group, signal.SIGTERM)
                except ProcessLookupError: pass
                until = time.monotonic()+5
                while members(group) and time.monotonic() < until:
                    time.sleep(.1)
                if members(group):
                    try: os.killpg(group, signal.SIGKILL)
                    except ProcessLookupError: pass
            active.wait(timeout=5)
            report['group_closed'] = not members(group)
            if not report['group_closed']:
                report['status'] = 'BLOCKED_SHUTDOWN_UNVERIFIED'
        report['elapsed_seconds'] = time.monotonic()-started
        try:
            after, current = validate(args.fixture)
            report['fixture_unchanged'] = before == after
            report['source_unchanged'] = inputs == current
            if not report['fixture_unchanged'] or not report['source_unchanged']:
                report['status'] = 'FAIL_SOURCE_OR_FIXTURE_CHANGED'
        except Exception as error:
            report.update(status='FAIL_SOURCE_OR_FIXTURE_CHANGED', final_validation_error=str(error))
        (folder/'report.json').write_text(json.dumps(report, indent=2)+'\n')
        print(report['status'], folder)
    return 0 if report['status'] == 'PASS_DIAGNOSTIC_ONLY' else 1

if __name__ == '__main__':
    raise SystemExit(main())
