#!/usr/bin/env python3
"""Build an owned C-only public-fixture reference, NOT an app dependency.

Pinned SQLCipher + pinned LTC source list minus its RNG fallback + the owned
sodium adapter. Reuses an exact observed Android sodium build, whose complete
source-to-binary/distribution admission remains separate. One compiler at a
time; all descendants retain the shared resource lease. Outputs are retained.
"""
from pathlib import Path, PurePosixPath
import datetime
import json
import os
import shutil
import signal

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated
from probe_sqlcipher_entropy import extract_sodium_headers, ARCHIVE_SHA as SODIUM_SOURCE_SHA
from build_sqlcipher_android_reference import HOST, HEADER_SHA, AMALGAMATION_SHA

ROOT = Path(__file__).resolve().parents[1]
LTC = ROOT / '.toolchains/libtomcrypt-reference/476a9579ae94f32b9ea9e2747bfb04b302370259'
LTC_ARCHIVE_SHA = 'd4c18f3ad1acb4c13ebde0f0956e792465f0c9cbd5d4862a327e5f0926f523fb'
LTC_MANIFEST_SHA = 'b51a6c2dd9751f9a52d0baf93a71d32fa737b401b4cf20be7f6a7474344850c5'
LTC_BUILD_SHA = 'ac530e26a3bff3cbdb717430159096651a75e105b375b29ff1ac91fc84cd86da'
SODIUM = ROOT / 'apps/docorg/build/app/generated/jniLibs/copyJniLibsflutterBuildDebug/arm64-v8a/libsodium.so'
SODIUM_SHA = '62d06c4c5a202dc571688ad03f7d0c5104ba8038eeba1921053808ab3d36d6db'


def sources():
    if (sha(LTC / 'source.tar.gz') != LTC_ARCHIVE_SHA or
            sha(LTC / 'manifest.json') != LTC_MANIFEST_SHA or
            sha(LTC / 'android-upstream.mk') != LTC_BUILD_SHA):
        raise RuntimeError('Pinned LTC reference differs')
    manifest = json.loads((LTC / 'manifest.json').read_text())
    rows = manifest['files']
    expected = {row['path'] for row in rows}
    actual = set()
    for path in (LTC / 'source').rglob('*'):
        if path.is_symlink():
            raise RuntimeError('Linked reference source refused')
        if path.is_file():
            actual.add(str(path.relative_to(LTC / 'source')))
    if actual != expected or len(rows) != 533:
        raise RuntimeError('LTC source inventory differs')
    for row in rows:
        path = LTC / 'source' / row['path']
        if path.stat().st_size != row['bytes'] or sha(path) != row['sha256']:
            raise RuntimeError('LTC source bytes differ')
    text = (LTC / 'android-upstream.mk').read_text()
    selected = text.split('LOCAL_SRC_FILES :=', 1)[1].split('LOCAL_C_INCLUDES', 1)[0]
    names = selected.replace('\\\n', ' ').split()
    if len(names) != 419 or len(set(names)) != len(names):
        raise RuntimeError('Pinned LTC source-list count differs')
    fallback = 'src/src/prngs/rng_get_bytes.c'
    if names.count(fallback) != 1:
        raise RuntimeError('Expected exactly one excluded fallback')
    result = []
    for name in names:
        if name == fallback:
            continue
        path = PurePosixPath(name)
        if (not name.startswith('src/') or not name.endswith('.c') or
                path.is_absolute() or '..' in path.parts or '\\' in name):
            raise RuntimeError('Unexpected source-list path')
        relative = str(PurePosixPath(*path.parts[1:]))
        if relative not in expected:
            raise RuntimeError('Source list outside pinned inventory')
        result.append(LTC / 'source' / relative)
    return result


def main():
    lease = inherited_lease_fd()
    selected = sources()
    if (sha(HOST / 'sqlite3.h') != HEADER_SHA or sha(HOST / 'sqlite3.c') != AMALGAMATION_SHA
            or SODIUM.is_symlink() or sha(SODIUM) != SODIUM_SHA):
        raise RuntimeError('SQLCipher or observed sodium artifact differs')
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = LTC / (f'owned-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    objects = folder / 'objects'; objects.mkdir(mode=0o700)
    report = folder / 'report.json'
    state = {'status': 'PENDING', 'scope': 'C-only generated reference, no app keys/dependency',
             'ltc_archive_sha256': LTC_ARCHIVE_SHA, 'ltc_build_file_sha256': LTC_BUILD_SHA,
             'excluded_source': 'src/prngs/rng_get_bytes.c', 'source_count': len(selected),
             'sodium_source_sha256': SODIUM_SOURCE_SHA, 'sodium_artifact_sha256': SODIUM_SHA,
             'sodium_source_binary_reproduction': 'NOT_RUN', 'steps': [],
             'app_worker_keys_os_entropy_fault_and_16k_runtime': 'NOT_RUN'}
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C', 'TMPDIR': str(folder),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    ndk = ROOT / '.toolchains/android-sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/darwin-x86_64/bin'
    compiler = ndk / 'aarch64-linux-android23-clang'

    def command(name, args, timeout=90):
        log = folder / (name + '.log')
        with log.open('x') as output:
            code = run_leased_process([str(a) for a in args], cwd=folder, env=env,
                                      output=output, lease=lease, timeout=timeout)
        state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT))})
        if code:
            raise RuntimeError('Owned source build failed: ' + name)
        return log.read_text()

    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        state['compiler_version'] = command('compiler-version', [compiler, '--version'])
        include = folder / 'include/sodium'
        state['headers'] = extract_sodium_headers(include)
        proof = ROOT / 'tools/sqlcipher-proof'
        owned_names = ['EntropyBridge.c', 'EntropyBridge.h', 'CommonCryptoProof.c',
                       'OwnedReference.c', 'OwnedReferenceLauncher.c', 'owned-reference.map']
        state['owned_sources'] = {name: sha(proof / name) for name in owned_names}
        common = ['-O2', '-fPIC', '-ffunction-sections', '-fdata-sections',
                  '-fstack-protector-strong', '-D_FORTIFY_SOURCE=2']
        ltc_headers = LTC / 'source/src/headers'
        compiled = []
        for i, source in enumerate(selected):
            target = objects / f'ltc-{i:04d}.o'
            command(f'ltc-{i:04d}', [compiler, *common, '-DLTC_SOURCE',
                    '-DLTC_NO_TEST', '-I', ltc_headers, '-c', source, '-o', target])
            compiled.append(target)
            if (i + 1) % 100 == 0:
                print('LTC serial source compile', i + 1, '/', len(selected), flush=True)
        archive = folder / 'libtomcrypt-owned.a'
        command('archive', [ndk / 'llvm-ar', 'rcs', archive, *compiled])
        symbols = command('ltc-symbols', [ndk / 'llvm-nm', '--defined-only', archive])
        if any(line.split()[-1:] == ['rng_get_bytes'] for line in symbols.splitlines()):
            raise RuntimeError('Excluded fallback unexpectedly defined')
        sql_flags = ['-DSQLITE_HAS_CODEC', '-DSQLCIPHER_CRYPTO_LIBTOMCRYPT',
                     '-DSQLITE_TEMP_STORE=3', '-DSQLITE_THREADSAFE=1',
                     '-DSQLITE_EXTRA_INIT=sqlcipher_extra_init',
                     '-DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown',
                     '-DSQLCIPHER_OMIT_LOG_DEVICE', '-DSQLCIPHER_OMIT_DEFAULT_LOGGING',
                     '-DSQLITE_OMIT_LOAD_EXTENSION']
        sql = objects / 'sqlcipher.o'
        command('sqlcipher', [compiler, *common, *sql_flags, '-I', ltc_headers,
                             '-c', HOST / 'sqlite3.c', '-o', sql], timeout=180)
        own = []
        for name in ['EntropyBridge.c', 'CommonCryptoProof.c', 'OwnedReference.c']:
            target = objects / (name + '.o')
            flags = ['-std=c11', '-Wall', '-Wextra', '-Werror']
            if name == 'CommonCryptoProof.c':
                flags += ['-DSQLITE_HAS_CODEC', '-Dmain=docsafe_reference_main',
                          '-DDOCSAFE_REFERENCE_ENTROPY', '-DDOCSAFE_REFERENCE_PROVIDER="libtomcrypt"',
                          '-DDOCSAFE_REFERENCE_BANNER="PASS_SQLCIPHER_OWNED_REFERENCE"']
            command(name.replace('.', '-'), [compiler, *common, *flags, '-I', include.parent,
                    '-I', HOST, '-c', proof / name, '-o', target])
            own.append(target)
        sodium = folder / 'libsodium.so'
        shutil.copyfile(SODIUM, sodium)
        library = folder / 'libdocsafe_index_reference.so'
        command('shared-link', [compiler, '-shared', *own, sql, archive,
                '-L', folder, '-lsodium', '-Wl,--no-undefined', '-Wl,--gc-sections',
                '-Wl,-z,relro,-z,now', '-Wl,-z,max-page-size=16384',
                '-Wl,-z,common-page-size=16384', '-Wl,-soname,libdocsafe_index_reference.so',
                '-Wl,--version-script=' + str(proof / 'owned-reference.map'), '-o', library])
        exports = command('exports', [ndk / 'llvm-readelf', '--dyn-syms', '--dynamic', library])
        defined = {parts[7].split('@')[0] for line in exports.splitlines()
                   if len(parts := line.split()) >= 8 and parts[3] == 'FUNC'
                   and parts[4] in ('GLOBAL', 'WEAK') and parts[6] != 'UND'}
        if defined != {'docsafe_generated_index_probe'}:
            raise RuntimeError('Unexpected exported code symbols')
        binary = folder / 'owned-arm64-proof'
        command('launcher', [compiler, '-Wall', '-Wextra', '-Werror',
                proof / 'OwnedReferenceLauncher.c', '-L', folder, '-ldocsafe_index_reference',
                '-Wl,--no-undefined', '-o', binary])
        command('elf-headers', [ndk / 'llvm-readelf', '--program-headers', library, sodium, binary])
        if (sources() != selected or sha(SODIUM) != SODIUM_SHA or
                sha(HOST / 'sqlite3.c') != AMALGAMATION_SHA or sha(HOST / 'sqlite3.h') != HEADER_SHA):
            raise RuntimeError('Reference input changed during build')
        if any(sha(proof / name) != digest for name, digest in state['owned_sources'].items()):
            raise RuntimeError('Owned source changed during build')
        state['artifacts'] = [{'path': str(p.relative_to(ROOT)), 'bytes': p.stat().st_size,
                                'sha256': sha(p)} for p in [binary, library, sodium]]
        state.update(status='BUILT_NOT_RUNTIME_ADMITTED', exported_functions=sorted(defined),
                     excluded_fallback_symbol_defined=False)
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        pending = report.with_suffix('.tmp')
        with pending.open('x') as output:
            output.write(json.dumps(state, indent=2) + '\n')
            output.flush(); os.fsync(output.fileno())
        os.replace(pending, report)
        signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
