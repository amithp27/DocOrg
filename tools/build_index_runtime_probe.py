#!/usr/bin/env python3
"""Build the separate real-owner/Binder/native generated-index runtime APK. Never installs or opens it.

No Gradle, network, main app or wallet inputs. SDK tools run serially under the
shared lease; ephemeral test signing material stays in the ignored directory.
"""
from pathlib import Path
import datetime
import json
import os
import signal
import zipfile

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated
from probe_sqlcipher_owned_emulator import atomic_json, ROOT


PACKAGE = 'dev.docsafe.indexruntimeprobe'

def probe_sources(root):
    folder = root / 'tools/index-runtime-proof'
    files = {str(p.relative_to(root)): p for p in [folder / 'IndexRuntimeProbeActivity.kt', folder / 'AndroidManifest.xml',
        root / 'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/IndexWorkerOwner.kt',
        root / 'tools/build_index_runtime_probe.py', root / 'tools/probe_index_runtime_owned_emulator.py',
        *[root / 'tools' / n for n in ['resource_job.py','probe_sqlcipher_commoncrypto.py','probe_sqlcipher_owned_emulator.py',
        'build_sqlcipher_owned_reference.py','build_sqlcipher_android_reference.py','probe_sqlcipher_entropy.py']]]}
    native = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/index'
    files.update({str(p.relative_to(root)): p for p in [native / n for n in ['NativeIndex.java','IndexWire.java','DocSafeIndexService.java']]})
    return files


def elf_constraints(path):
    """Inspect actual ELF64 bytes, including exports/needed libs; report text alone is not an oracle."""
    import struct
    if not 4096 <= path.stat().st_size <= 40000000: raise RuntimeError('ELF size bounds')
    b = path.read_bytes()
    if len(b) < 64 or b[:6] != b'\x7fELF\x02\x01':
        raise RuntimeError('Expected little-endian ELF64')
    u = lambda fmt, offset: struct.unpack_from('<' + fmt, b, offset)
    if u('HH',16) != (3,183): raise RuntimeError('Expected arm64 shared object')
    phoff, shoff = u('QQ',32); phsize, phnum, shsize, shnum = u('HHHH',54)
    if phsize != 56 or shsize != 64 or not 0 < phnum <= 1024 or not 0 < shnum <= 8192: raise RuntimeError('ELF table bounds')
    if phoff+phsize*phnum > len(b) or shoff+shsize*shnum > len(b): raise RuntimeError('ELF table extent')
    ph = [u('IIQQQQQQ',phoff+i*phsize) for i in range(phnum)]
    loads = [x for x in ph if x[0] == 1]
    if not loads or any(x[7] < 16384 or x[2] % x[7] != x[3] % x[7] for x in loads):
        raise RuntimeError('ELF 16KiB LOAD alignment')
    sections = [u('IIQQQQIIQQ',shoff+i*shsize) for i in range(shnum)]
    def cstring(table, at):
        end = table.find(b'\0',at)
        if at < 0 or end < at: raise RuntimeError('ELF string bounds')
        return table[at:end].decode('ascii')
    exports = set(); needed = []
    for section in sections:
        if section[1] not in (6,11): continue
        if section[4]+section[5] > len(b): raise RuntimeError('ELF section extent')
        if section[6] >= len(sections): raise RuntimeError('ELF string section')
        strings = sections[section[6]]
        if strings[4]+strings[5] > len(b): raise RuntimeError('ELF string extent')
        table = b[strings[4]:strings[4]+strings[5]]
        size = 24 if section[1] == 11 else 16
        if section[9] != size or section[5] % size: raise RuntimeError('ELF entry bounds')
        for at in range(section[4], section[4]+section[5],size):
            if section[1] == 11:
                name,info,other,index,value,n = u('IBBHQQ',at)
                if info >> 4 in (1,2) and info & 15 == 2 and index != 0:
                    exports.add(cstring(table,name))
            else:
                tag,value = u('qQ',at)
                if tag == 1: needed.append(cstring(table,value))
    if path.name == 'libdocsafe_index.so':
        wanted = {'JNI_OnLoad', *['Java_dev_docorg_docorg_index_NativeIndex_'+n for n in
                    ['open','begin','putBatch','remove','flush','finish','admit','query','interrupt','close']]}
        if exports != wanted or 'libsodium.so' not in needed or set(needed) - {'libsodium.so','libc.so','libdl.so','libm.so','liblog.so'}:
            raise RuntimeError('Native symbol/dependency boundary')
    return {'machine':'AArch64','load_count':len(loads),'minimum_load_alignment':min(x[7] for x in loads),
            'exports':sorted(exports),'needed':needed}


def load_native(report):
    from build_sqlcipher_owned_reference import SODIUM_SHA
    report = report.resolve(strict=True)
    if not report.is_relative_to(ROOT / '.local/verification') or report.name != 'report.json' or report.stat().st_size > 1048576:
        raise RuntimeError('Native report scope/bounds')
    state = json.loads(report.read_text())
    if state.get('status') != 'BUILT_NOT_RUNTIME_ADMITTED' or state.get('source_unchanged') is not True:
        raise RuntimeError('Native report not ready')
    index = 'apps/docorg/android/app/src/debug/jni/index/'
    expected = [index+n for n in ['docsafe_index.c','docsafe_index.h','docsafe_index_jni.c','index_android_init.c','index-android.map']]
    expected += ['tools/sqlcipher-proof/EntropyBridge.c','tools/sqlcipher-proof/EntropyBridge.h','tools/build_index_android.py']
    if state.get('inputs') != {name: sha(ROOT/name) for name in expected}:
        raise RuntimeError('Native report source differs: fresh native build required')
    if not state.get('steps') or any(step.get('exit') != 0 for step in state['steps']): raise RuntimeError('Native build steps incomplete')
    if state.get('sodium_artifact_sha256') != SODIUM_SHA: raise RuntimeError('Sodium pin differs')
    libs = {name:report.parent/name for name in ['libdocsafe_index.so','libsodium.so']}
    for name,path in libs.items():
        if path.is_symlink() or not path.is_file() or not 4096 <= path.stat().st_size <= 40000000 or sha(path) != state['artifacts'].get(name):
            raise RuntimeError('Native artifact differs')
    if sha(libs['libsodium.so']) != SODIUM_SHA: raise RuntimeError('Sodium artifact differs')
    constraints = {name:elf_constraints(path) for name,path in libs.items()}
    if constraints['libdocsafe_index.so']['exports'] != state.get('exports'): raise RuntimeError('Export report differs')
    return libs, {'report':str(report.relative_to(ROOT)),'sha256':sha(report),'inputs':state['inputs'],
                  'artifacts':{name:sha(path) for name,path in libs.items()},'elf':constraints}


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-report',type=Path,required=True)
    args = parser.parse_args()
    lease = inherited_lease_fd()
    libraries, native_identity = load_native(args.native_report)
    source = ROOT / 'tools/index-runtime-proof'
    files = probe_sources(ROOT)
    hashes = {name: sha(path) for name, path in files.items()}
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = ROOT / '.local/verification' / (f'index-runtime-build-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    report = folder / 'report.json'
    state = {'status': 'PENDING', 'scope': 'Real owner/Binder/native encrypted-index generated fixture; runtime NOT_RUN',
             'package': PACKAGE, 'native': native_identity, 'sources': hashes, 'steps': [],
             'java_resource_options': {'javac': '-J-Xmx96m', 'JAVA_OPTS': '-Xmx256m'},
             'runtime_sqlite_jni_and_key_custody': 'NOT_RUN'}
    atomic_json(report, state)
    sdk = ROOT / '.toolchains/android-sdk'
    java = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home'
    versions = []
    for item in (sdk / 'build-tools').iterdir():
        if all((item / name).is_file() for name in ['aapt2', 'd8', 'zipalign', 'apksigner']):
            try:
                versions.append((tuple(map(int, item.name.split('.'))), item))
            except ValueError:
                continue
    build = max(versions)[1]
    android = sdk / 'platforms/android-36/android.jar'
    cache = ROOT / '.toolchains/gradle-cache/caches/modules-2/files-2.1'
    def jar(group,name,version):
        found = list((cache/group/name/version).glob('*/*.jar'))
        if len(found) != 1: raise RuntimeError('Ambiguous cached compiler artifact '+name)
        return found[0]
    compiler = [jar('org.jetbrains.kotlin',n,'2.4.0') for n in ['kotlin-compiler-embeddable','kotlin-build-tools-api',
        'kotlin-stdlib','kotlin-script-runtime','kotlin-daemon-embeddable']]
    compiler += [jar('org.jetbrains.kotlin','kotlin-reflect','1.6.10'),jar('org.jetbrains.kotlinx','kotlinx-coroutines-core-jvm','1.8.0'),jar('org.jetbrains','annotations','23.0.0')]
    std, annotation = compiler[2], compiler[-1]
    tool_inputs = [android,*compiler,*[build/n for n in ['aapt2','d8','zipalign','apksigner']],java/'bin/java',java/'bin/javac',java/'bin/keytool']
    state['tool_inputs'] = {str(p.relative_to(ROOT)):sha(p) for p in tool_inputs}
    env = {'PATH': str(java / 'bin') + ':/usr/bin:/bin', 'JAVA_HOME': str(java), 'LANG': 'C',
           'JAVA_OPTS': '-Xmx256m',
           'TMPDIR': str(folder), LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}

    def command(name, args, timeout=45):
        log = folder / (name + '.log')
        with log.open('x') as output:
            code = run_leased_process([str(a) for a in args], cwd=folder, env=env,
                                      output=output, lease=lease, timeout=timeout)
        state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT)), 'command':[str(a) for a in args]})
        if code:
            raise RuntimeError('Probe build failed: ' + name)
        return log.read_text()

    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        state['jdk'] = command('java-version', [java / 'bin/java', '-version'])
        state['build_tools'] = build.name
        state['android_jar_sha256'] = sha(android)
        classes = folder / 'classes'; classes.mkdir(mode=0o700)
        dex = folder / 'dex'; dex.mkdir(mode=0o700)
        command('javac', [java / 'bin/javac', '-J-Xmx96m', '-source', '17', '-target', '17',
                '-encoding', 'UTF-8', '-cp', android, '-d', classes,
                *[path for name, path in files.items() if name.endswith('.java')]])
        kotlin = folder / 'kotlin'; kotlin.mkdir()
        command('kotlin',[java/'bin/java','-Xmx384m','-XX:ActiveProcessorCount=2','-cp',':'.join(map(str,compiler)),
            'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-jvm-target','17',
            '-classpath',':'.join(map(str,[android,classes,std,annotation])),'-d',kotlin,
            *[p for n,p in files.items() if n.endswith('.kt')]],timeout=90)
        command('dex', [build / 'd8', '--lib', android, '--min-api', '30',
                        '--output', dex, *sorted(classes.rglob('*.class')),*sorted(kotlin.rglob('*.class')),std])
        unsigned = folder / 'unsigned.apk'; aligned = folder / 'aligned.apk'; signed = folder / 'probe.apk'
        command('package', [build / 'aapt2', 'link', '-I', android, '--manifest',
                             source / 'AndroidManifest.xml', '-o', unsigned])
        with zipfile.ZipFile(unsigned, 'a') as apk:
            for path in dex.glob('classes*.dex'): apk.write(path,path.name)
            for name,path in libraries.items(): apk.write(path,'lib/arm64-v8a/'+name)
        command('align', [build / 'zipalign', '-f', '4', unsigned, aligned])
        key = folder / 'ephemeral-public-probe.p12'
        # Public development-only password; no production signing identity.
        command('test-signing', [java / 'bin/keytool', '-genkeypair', '-keystore', key,
                '-storetype', 'PKCS12', '-alias', 'probe', '-keyalg', 'RSA', '-keysize', '2048',
                '-validity', '2', '-dname', 'CN=DocSafe Generated Worker Probe',
                '-storepass', 'docsafe-public-probe', '-keypass', 'docsafe-public-probe', '-noprompt'])
        command('sign', [build / 'apksigner', 'sign', '--ks', key, '--ks-key-alias', 'probe',
                '--ks-pass', 'pass:docsafe-public-probe', '--key-pass', 'pass:docsafe-public-probe',
                '--out', signed, aligned])
        command('verify-signature', [build / 'apksigner', 'verify', signed])
        command('manifest', [build / 'aapt2', 'dump', 'xmltree', '--file', 'AndroidManifest.xml', signed])
        with zipfile.ZipFile(signed) as apk:
            if {n for n in apk.namelist() if n.startswith('lib/')} != {'lib/arm64-v8a/'+n for n in libraries}:
                raise RuntimeError('Unexpected native libraries')
            for name in libraries:
                import hashlib
                if hashlib.sha256(apk.read('lib/arm64-v8a/'+name)).hexdigest() != native_identity['artifacts'][name]:
                    raise RuntimeError('Packaged native bytes differ')
        if any(sha(files[name]) != digest for name, digest in hashes.items()):
            raise RuntimeError('Probe source changed during build')
        if state['tool_inputs'] != {str(p.relative_to(ROOT)):sha(p) for p in tool_inputs} or load_native(args.native_report)[1] != native_identity:
            raise RuntimeError('Tool/native inputs changed')
        state['inputs_unchanged'] = True
        state.update(status='BUILT_NOT_RUNTIME_ADMITTED', apk=str(signed.relative_to(ROOT)),
                     apk_bytes=signed.stat().st_size, apk_sha256=sha(signed))
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        atomic_json(report, state)
        signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
