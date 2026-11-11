#!/usr/bin/env python3
"""Isolated pinned-source feasibility. Run through tools/resource_job.py.

No application dependency, production database, real key or device input.
The separately fetched reference must match its pinned archive and inventory.
"""
from pathlib import Path
import datetime
import hashlib
import json
import os
import plistlib
import signal
import subprocess
import sys

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV

ROOT = Path(__file__).resolve().parents[1]
COMMIT = '355d4db92d3404e71faa8088d071a71d767807f4'
ARCHIVE_SHA = 'fc5394c916beeabb1f43e2ac97d0827f36e8917f6675a00cca54537c32cb36a2'
MANIFEST_SHA = 'e20f2d7eb30708aa67d5c2be983445c4e73d88312398ee124b229d4ffa30f0c2'
CACHE = ROOT / '.toolchains/sqlcipher-reference' / COMMIT
SOURCE = CACHE / 'source'
EVIDENCE = ROOT / '.local/verification/sqlcipher-reference-attempts'
XCODE = Path('/Applications/Xcode.app/Contents/Developer')
FLAGS = [
    '-O0', '-DSQLITE_HAS_CODEC', '-DSQLCIPHER_CRYPTO_CC',
    '-DSQLITE_TEMP_STORE=3', '-DSQLITE_THREADSAFE=1',
    '-DSQLITE_EXTRA_INIT=sqlcipher_extra_init',
    '-DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown',
    '-DSQLITE_OMIT_LOAD_EXTENSION',
]


def sha(path):
    digest = hashlib.sha256()
    with path.open('rb') as incoming:
        for chunk in iter(lambda: incoming.read(65536), b''):
            digest.update(chunk)
    return digest.hexdigest()


def check_source():
    if CACHE.is_symlink() or SOURCE.is_symlink():
        raise RuntimeError('Reference link refused')
    manifest_path = CACHE / 'manifest.json'
    if (sha(CACHE / 'source.tar.gz') != ARCHIVE_SHA or
            sha(manifest_path) != MANIFEST_SHA):
        raise RuntimeError('Reference pins do not match')
    manifest = json.loads(manifest_path.read_text())
    expected = {row['path'] for row in manifest['files']}
    actual = set()
    for path in SOURCE.rglob('*'):
        if path.is_symlink():
            raise RuntimeError('Reference source link refused')
        if path.is_file():
            actual.add(str(path.relative_to(SOURCE)))
    if actual != expected or len(actual) != 2325:
        raise RuntimeError('Reference source inventory changed')
    for row in manifest['files']:
        path = SOURCE / row['path']
        if path.stat().st_size != row['bytes'] or sha(path) != row['sha256']:
            raise RuntimeError('Reference source bytes changed')


def run_leased_process(args, *, cwd, env, output, lease, timeout):
    process = subprocess.Popen(args, cwd=cwd, env=env, stdout=output,
                               stderr=subprocess.STDOUT, start_new_session=True,
                               pass_fds=(lease,))
    try:
        process.wait(timeout=timeout)
    except BaseException:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()
        raise
    return process.returncode


def terminated(_signal, _frame):
    raise InterruptedError('Owned feasibility job terminated')


def main():
    lease = inherited_lease_fd()
    check_source()
    version = plistlib.loads((XCODE.parent / 'version.plist').read_bytes())
    if version.get('CFBundleShortVersionString') != '15.4':
        raise RuntimeError('This feasibility packet requires Xcode15.4')
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    identity = f'{stamp}-{os.getpid()}'
    build = CACHE / ('feasibility-' + identity)
    build.mkdir(mode=0o700)
    temporary = build / 'temporary'
    temporary.mkdir(mode=0o700)
    fixtures = build / 'generated-only'
    fixtures.mkdir(mode=0o700)
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    report = EVIDENCE / (identity + '.json')
    # Unique attempt history; failures and derived files are retained.
    with report.open('x') as output:
        json.dump({'status': 'PENDING', 'build': str(build.relative_to(ROOT))}, output)
    state = {
        'status': 'PENDING', 'scope': 'Generated CommonCrypto source feasibility only',
        'source_commit': COMMIT, 'archive_sha256': ARCHIVE_SHA,
        'inventory_sha256': MANIFEST_SHA, 'xcode': version,
        'build': str(build.relative_to(ROOT)), 'steps': [],
        'app_dependency_or_runtime_admission': False,
        'provider_hardware_ios_runtime_and_live_temp_journals': 'NOT_RUN',
    }
    # Keep credentials, provider tokens and unrelated build flags out of tools.
    env = {
        'PATH': '/usr/bin:/bin:/usr/sbin:/sbin', 'LANG': 'C', 'LC_ALL': 'C',
        'DEVELOPER_DIR': str(XCODE), 'TMPDIR': str(temporary),
        LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1',
    }
    if 'HOME' in os.environ:
        env['HOME'] = os.environ['HOME']

    def command(name, args, timeout=180):
        log = build / (name + '.log')
        with log.open('x') as output:
            code = run_leased_process(args, cwd=build, env=env, output=output,
                                      lease=lease, timeout=timeout)
        state['steps'].append({'name': name, 'exit': code,
                               'log': str(log.relative_to(ROOT))})
        if code:
            raise RuntimeError(f'Feasibility step failed: {name}; see retained log')
        print(name, 'PASS', flush=True)
        return log.read_text()

    previous_termination = signal.signal(signal.SIGTERM, terminated)
    try:
        clang = XCODE / 'Toolchains/XcodeDefault.xctoolchain/usr/bin/clang'
        state['compiler'] = command('compiler-version', [str(clang), '--version'])
        mac_sdk = command('mac-sdk', ['/usr/bin/xcrun', '--sdk', 'macosx',
                                     '--show-sdk-path']).strip()
        env.update({'CC': str(clang), 'CC_FOR_BUILD': str(clang),
                    'SDKROOT': mac_sdk, 'CFLAGS': ' '.join(FLAGS)})
        command('configure', ['/bin/sh', str(SOURCE / 'configure'),
                              '--disable-tcl', '--disable-shared'])
        command('amalgamation', ['/usr/bin/make', '-j1', 'sqlite3.c'])
        amalgamation = build / 'sqlite3.c'
        state['amalgamation_sha256'] = sha(amalgamation)
        binary = build / 'commoncrypto-proof'
        command('host-compile', [str(clang), *FLAGS, '-isysroot', mac_sdk,
                                '-I', str(build), str(amalgamation),
                                str(ROOT / 'tools/sqlcipher-proof/CommonCryptoProof.c'),
                                '-framework', 'Security', '-framework',
                                'CoreFoundation', '-o', str(binary)])
        runtime = command('host-runtime', [str(binary), str(fixtures)], timeout=30)
        if 'PASS_SQLCIPHER_COMMONCRYPTO_REFERENCE groups=6' not in runtime:
            raise RuntimeError('Missing generated runtime result')
        rows = []
        for path in fixtures.iterdir():
            if path.is_symlink() or not path.is_file() or path.stat().st_size > 1048576:
                raise RuntimeError('Unexpected fixture output')
            data = path.read_bytes()
            if (b'SQLite format 3\x00' in data or
                    b'DocSafe-generated-projection-marker' in data):
                raise RuntimeError('Plaintext marker in remaining database output')
            rows.append({'path': path.name, 'bytes': len(data), 'sha256': sha(path)})
        if {row['path'] for row in rows} != {'healthy.db', 'altered.db'}:
            raise RuntimeError('Unexpected fixture namespace')
        state['remaining_fixture_outputs'] = rows
        ios_sdk = command('ios-sdk', ['/usr/bin/xcrun', '--sdk', 'iphoneos',
                                     '--show-sdk-path']).strip()
        command('ios-object-compile', [str(clang), *FLAGS, '-target',
                                      'arm64-apple-ios13.0', '-isysroot', ios_sdk,
                                      '-I', str(build), '-c', str(amalgamation),
                                      '-o', str(build / 'sqlcipher-ios-arm64.o')])
        state['ios_object_sha256'] = sha(build / 'sqlcipher-ios-arm64.o')
        check_source()
        state['status'] = 'PASS'
    except BaseException as error:
        state['status'] = 'FAIL'
        # No key or SQL-value arguments enter error descriptions.
        state['failure_type'] = type(error).__name__
        raise
    finally:
        final = report.with_suffix('.final.tmp')
        with final.open('x') as output:
            output.write(json.dumps(state, indent=2) + '\n')
            output.flush()
            os.fsync(output.fileno())
        os.replace(final, report)
        signal.signal(signal.SIGTERM, previous_termination)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
