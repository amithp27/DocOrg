#!/usr/bin/env python3
"""Build a standalone public-fixture C test, not an app/Java wallet adapter.

Run through resource_job.py. First audit the pinned Android artifact. Outputs
are ignored, uniquely owned and retained; no device or app state is touched.
"""
from pathlib import Path
import datetime
import json
import os
import signal
import sys

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, FLAGS, XCODE, terminated

ROOT = Path(__file__).resolve().parents[1]
AAR_SHA = '1e57857adfd29e2f5ddb4686e1e5ec6659920220d4bf182fdb5ef085b5577100'
ARM64_SHA = '46a06f81da976f690c18c79e58f7742a2b1aa144301a35a0bb81ffa32da73756'
HEADER_SHA = 'e36eb6ed4de77e56a633866a8f84ed339785662d0cf79cf099f420b638bf28ec'
AMALGAMATION_SHA = '8cd2347d18886fee4651153fabeeeffb7cec008700987dab1c00261febc4220f'
HOST = ROOT / ('.toolchains/sqlcipher-reference/355d4db92d3404e71faa8088d071a71d767807f4/'
               'feasibility-20261111T195358619741Z-62498')


def main():
    lease = inherited_lease_fd()
    if len(sys.argv) != 2:
        raise SystemExit('Pass the inspected Android artifact JSON report')
    evidence = Path(sys.argv[1]).resolve(strict=True)
    if ROOT not in evidence.parents or evidence.stat().st_size > 65536:
        raise RuntimeError('Artifact report scope/bounds')
    audit = json.loads(evidence.read_text())
    if audit['status'] != 'INSPECTED_NOT_ADMITTED' or audit['version'] != '4.20.0':
        raise RuntimeError('Expected pinned artifact inspection')
    aar = ROOT / next(row['path'] for row in audit['artifacts'] if row['path'].endswith('.aar'))
    library = aar.parent / 'arm64-v8a/libsqlcipher.so'
    allowed = (ROOT / '.toolchains/sqlcipher-android-reference').resolve()
    if allowed not in aar.resolve().parents or allowed not in library.resolve().parents:
        raise RuntimeError('Artifact path scope')
    if sha(aar) != AAR_SHA or sha(library) != ARM64_SHA:
        raise RuntimeError('Android artifact pins')
    if sha(HOST / 'sqlite3.h') != HEADER_SHA or sha(HOST / 'sqlite3.c') != AMALGAMATION_SHA:
        raise RuntimeError('Generated reference headers/source pins')
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + f'-{os.getpid()}'
    build = aar.parent / ('native-' + stamp)
    build.mkdir(mode=0o700)
    fixture = build / 'host-generated-only'
    fixture.mkdir(mode=0o700)
    temporary = build / 'temporary'
    temporary.mkdir(mode=0o700)
    state = {
        'status': 'PENDING', 'scope': 'Standalone C public fixtures only; not a JNI/app adapter',
        'artifact_report': str(evidence.relative_to(ROOT)), 'aar_sha256': AAR_SHA,
        'arm64_library_sha256': ARM64_SHA, 'header_sha256': HEADER_SHA,
        'fixture_source_sha256': sha(ROOT / 'tools/sqlcipher-proof/CommonCryptoProof.c'),
        'build': str(build.relative_to(ROOT)), 'steps': [], 'device_runtime': 'NOT_RUN',
        'app_dependency_or_admission': False,
    }
    report_dir = ROOT / '.local/verification/sqlcipher-android-native-attempts'
    report_dir.mkdir(exist_ok=True)
    report = report_dir / (stamp + '.json')
    with report.open('x') as output:
        json.dump(state, output)
    env = {'PATH': '/usr/bin:/bin:/usr/sbin:/sbin', 'LANG': 'C', 'LC_ALL': 'C',
           'DEVELOPER_DIR': str(XCODE), 'TMPDIR': str(temporary),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    if 'HOME' in os.environ:
        env['HOME'] = os.environ['HOME']

    def command(name, args, timeout=90):
        log = build / (name + '.log')
        with log.open('x') as output:
            code = run_leased_process(args, cwd=build, env=env, output=output,
                                      lease=lease, timeout=timeout)
        state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT))})
        if code:
            raise RuntimeError(f'Reference build failed: {name}; see retained log')
        print(name, 'PASS', flush=True)
        return log.read_text()

    previous_termination = signal.signal(signal.SIGTERM, terminated)
    try:
        clang = XCODE / 'Toolchains/XcodeDefault.xctoolchain/usr/bin/clang'
        mac_sdk = command('mac-sdk', ['/usr/bin/xcrun', '--sdk', 'macosx', '--show-sdk-path']).strip()
        host_binary = build / 'host-proof'
        command('host-default-regression-compile', [str(clang), *FLAGS, '-isysroot', mac_sdk,
                '-I', str(HOST), str(HOST / 'sqlite3.c'),
                str(ROOT / 'tools/sqlcipher-proof/CommonCryptoProof.c'),
                '-framework', 'Security', '-framework', 'CoreFoundation', '-o', str(host_binary)])
        result = command('host-default-regression', [str(host_binary), str(fixture)], 30)
        if 'PASS_SQLCIPHER_COMMONCRYPTO_REFERENCE groups=6' not in result:
            raise RuntimeError('Host default reference result missing')
        ndk = ROOT / '.toolchains/android-sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/darwin-x86_64/bin'
        compiler = ndk / 'aarch64-linux-android23-clang'
        state['ndk_compiler'] = command('ndk-version', [str(compiler), '--version'])
        binary = build / 'android-arm64-proof'
        command('android-compile', [str(compiler), '-Wall', '-Wextra', '-Werror',
                '-DSQLITE_HAS_CODEC', '-DDOCSAFE_REFERENCE_PROVIDER="libtomcrypt"',
                '-DDOCSAFE_REFERENCE_TEMP_OPTION="TEMP_STORE=2"',
                '-DDOCSAFE_REFERENCE_BANNER="PASS_SQLCIPHER_ANDROID_REFERENCE"',
                '-I', str(HOST), str(ROOT / 'tools/sqlcipher-proof/CommonCryptoProof.c'),
                '-L', str(library.parent), '-lsqlcipher', '-Wl,--no-undefined', '-o', str(binary)])
        state['elf_dynamic'] = command('android-dynamic', [str(ndk / 'llvm-readelf'),
                                                         '--dynamic', str(binary)])
        state['binary'] = str(binary.relative_to(ROOT))
        state['binary_sha256'] = sha(binary)
        state['library'] = str(library.relative_to(ROOT))
        state['status'] = 'BUILT_NOT_RUNTIME_ADMITTED'
    except BaseException as error:
        state['status'] = 'FAIL'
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
