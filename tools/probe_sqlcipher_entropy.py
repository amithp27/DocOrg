#!/usr/bin/env python3
"""Generated-only entropy adapter contract probe; no app or OS fault claim.

Compile against three exact pinned upstream sodium headers, but link test
stubs, not sodium. Every child and compiler retains the shared heavy lease.
"""
from pathlib import Path
import datetime
import hashlib
import json
import os
import signal
import tarfile

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, XCODE, terminated

ROOT = Path(__file__).resolve().parents[1]
ARCHIVE = ROOT / 'third_party/sodium/3rdparty/libsodium-1.0.22-stable.tar.gz'
ARCHIVE_SHA = '5d829f95ea7be72eedf373b197f01df765171da80619b1291692d3f854e10e46'


def extract_sodium_headers(include):
    if sha(ARCHIVE) != ARCHIVE_SHA:
        raise RuntimeError('Pinned sodium source archive mismatch')
    include.mkdir(mode=0o700, parents=True)
    rows = []
    with tarfile.open(ARCHIVE) as tar:
        members = tar.getmembers()
        for name in ['core.h', 'randombytes.h', 'export.h']:
            matches = [m for m in members if m.name.endswith(
                '/src/libsodium/include/sodium/' + name)]
            if len(matches) != 1 or not matches[0].isfile() or not 0 < matches[0].size <= 16384:
                raise RuntimeError('Pinned header type/size/identity')
            data = tar.extractfile(matches[0]).read(16385)
            if len(data) != matches[0].size:
                raise RuntimeError('Pinned header length')
            (include / name).open('xb').write(data)
            rows.append({'name': name, 'sha256': hashlib.sha256(data).hexdigest()})
    return rows


def main():
    lease = inherited_lease_fd()
    if sha(ARCHIVE) != ARCHIVE_SHA:
        raise RuntimeError('Pinned sodium source archive mismatch')
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = ROOT / '.local/verification' / (f'entropy-contract-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    state = {'status': 'PENDING', 'scope': 'Host stub/fork contract only',
             'sodium_source_archive_sha256': ARCHIVE_SHA, 'headers': [], 'steps': [],
             'actual_os_entropy_android_publication_and_tombstone_tests': 'NOT_RUN'}
    report = folder / 'report.json'
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C', 'TMPDIR': str(folder),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}

    def command(name, args):
        log = folder / (name + '.log')
        with log.open('x') as output:
            code = run_leased_process(args, cwd=folder, env=env, output=output,
                                      lease=lease, timeout=45)
        state['steps'].append({'name': name, 'exit': code,
                               'log': str(log.relative_to(ROOT))})
        if code:
            raise RuntimeError('Contract probe failed: ' + name)
        return log.read_text()

    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        include = folder / 'include/sodium'
        state['headers'] = extract_sodium_headers(include)
        source = ROOT / 'tools/sqlcipher-proof'
        state['sources'] = {name: sha(source / name) for name in
                            ['EntropyBridge.c', 'EntropyBridge.h', 'EntropyBridgeContractTest.c']}
        binary = folder / 'entropy-contract'
        compiler = XCODE / 'Toolchains/XcodeDefault.xctoolchain/usr/bin/clang'
        state['compiler_version'] = command('compiler-version', [str(compiler), '--version'])
        sdk = command('mac-sdk', ['/usr/bin/xcrun', '--sdk', 'macosx', '--show-sdk-path']).strip()
        command('compile', [str(compiler), '-std=c11', '-Wall', '-Wextra', '-Werror',
                           '-isysroot', sdk,
                           '-I', str(include.parent), str(source / 'EntropyBridge.c'),
                           str(source / 'EntropyBridgeContractTest.c'), '-o', str(binary)])
        result = command('runtime', [str(binary)])
        if 'PASS_ENTROPY_ADAPTER_CONTRACT groups=9 stubs_only=true os_and_android_faults=false' not in result:
            raise RuntimeError('Expected exact contract result')
        if any(sha(source / name) != digest for name, digest in state['sources'].items()):
            raise RuntimeError('Contract source changed during run')
        state.update(status='PASS_CONTRACT_ONLY', groups=9, binary_sha256=sha(binary))
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        pending = report.with_suffix('.tmp')
        with pending.open('x') as output:
            output.write(json.dumps(state, indent=2) + '\n')
            output.flush()
            os.fsync(output.fileno())
        os.replace(pending, report)
        signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
