#!/usr/bin/env python3
"""Build the separate Java-codec/bridge/Binder generated-index runtime APK. Never installs or opens it.

No Gradle, network, main app or wallet inputs. SDK tools run serially under the
shared lease; ephemeral test signing material stays in the ignored directory.
"""
from pathlib import Path
import datetime
import json
import os
import signal
import zipfile
import uuid
import re
import struct

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated
from probe_sqlcipher_owned_emulator import atomic_json, ROOT


PACKAGE_PREFIX = 'dev.docsafe.indexbridgeprobe.p'
from build_index_runtime_probe import load_native


def probe_sources(root):
    folder = root / 'tools/index-bridge-runtime-proof'
    paths = [folder/'IndexBridgeRuntimeProbeActivity.kt', folder/'AndroidManifest.xml',
        root/'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/IndexWorkerOwner.kt',
        root/'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/ExperimentalIndexBridge.kt']
    paths += [root/'tools'/name for name in ['build_index_bridge_runtime_probe.py',
        'probe_index_bridge_runtime_owned_emulator.py', 'build_index_runtime_probe.py',
        'resource_job.py', 'probe_sqlcipher_commoncrypto.py', 'probe_sqlcipher_owned_emulator.py',
        'build_sqlcipher_owned_reference.py', 'build_sqlcipher_android_reference.py', 'probe_sqlcipher_entropy.py']]
    native = root/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/index'
    paths += [native/name for name in ['NativeIndex.java','IndexWire.java','DocSafeIndexService.java']]
    return {str(path.relative_to(root)):path for path in paths}


def codec_classes(flutter, destination):
    """Copy real class bytes, transitively bounded; never include the 181MB engine jar."""
    def references(data):
        if data[:4] != b'\xca\xfe\xba\xbe': raise RuntimeError('Expected Java class')
        count = struct.unpack_from('>H',data,8)[0]
        at = 10; index = 1; strings = []
        while index < count:
            tag = data[at]; at += 1
            if tag == 1:
                size = struct.unpack_from('>H',data,at)[0]; at += 2
                strings.append(data[at:at+size].decode('utf-8')); at += size
            elif tag in (3,4,9,10,11,12,17,18): at += 4
            elif tag in (5,6): at += 8; index += 1
            elif tag in (7,8,16,19,20): at += 2
            elif tag == 15: at += 3
            else: raise RuntimeError('Unsupported class constant')
            if at > len(data): raise RuntimeError('Class constant extent')
            index += 1
        found = set()
        for text in strings:
            found.update(re.findall(r'L(io/flutter/[A-Za-z0-9_$/]+);',text))
            if re.fullmatch(r'io/flutter/[A-Za-z0-9_$/]+',text): found.add(text)
        return found
    pending = ['io/flutter/plugin/common/MethodChannel',
               'io/flutter/plugin/common/StandardMethodCodec','io/flutter/plugin/common/BinaryMessenger']
    selected = {}; total = 0
    with zipfile.ZipFile(flutter) as source:
        names = set(source.namelist())
        while pending:
            name = pending.pop()
            if name in selected: continue
            if not (name in ('io/flutter/Log','io/flutter/BuildConfig') or name.startswith('io/flutter/plugin/common/')):
                raise RuntimeError('Codec closure reaches engine/unapproved dependency: '+name)
            content = source.read(name+'.class')
            total += len(content)
            if len(selected) >= 128 or total > 2097152: raise RuntimeError('Codec closure size bound')
            selected[name] = content
            for dependency in references(content):
                if dependency+'.class' not in names: raise RuntimeError('Missing Flutter codec dependency')
                pending.append(dependency)
    import hashlib
    with zipfile.ZipFile(destination,'x',compression=zipfile.ZIP_DEFLATED) as output:
        for name,content in sorted(selected.items()): output.writestr(name+'.class',content)
    return {'classes':{name+'.class':hashlib.sha256(content).hexdigest() for name,content in sorted(selected.items())},
            'uncompressed_bytes':total, 'jar_sha256':sha(destination), 'flutter_jar_sha256':sha(flutter)}


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-report',type=Path,required=True)
    args = parser.parse_args()
    lease = inherited_lease_fd()
    libraries, native_identity = load_native(args.native_report)
    source = ROOT / 'tools/index-bridge-runtime-proof'
    files = probe_sources(ROOT)
    hashes = {name: sha(path) for name, path in files.items()}
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = ROOT / '.local/verification' / (f'index-bridge-runtime-build-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    package = PACKAGE_PREFIX + uuid.uuid4().hex
    manifest = folder/'AndroidManifest.xml'
    manifest.write_text((source/'AndroidManifest.xml').read_text().replace('__PROBE_PACKAGE__',package))
    report = folder / 'report.json'
    state = {'status': 'PENDING', 'scope': 'Real Flutter Java codec/bridge/Binder/native; synthetic authorization; runtime NOT_RUN',
             'package': package, 'native': native_identity, 'sources': hashes, 'steps': [],
             'java_resource_options': {'javac': '-J-Xmx96m', 'JAVA_OPTS': '-Xmx256m'},
             'runtime_sqlite_jni_and_key_custody': 'NOT_RUN'}
    atomic_json(report, state)
    sdk = ROOT / '.toolchains/android-sdk'
    java = ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home'
    build = sdk/'build-tools/36.0.0'
    if not all((build/name).is_file() for name in ['aapt2','d8','zipalign','apksigner']):
        raise RuntimeError('Pinned cached build-tools 36.0.0 unavailable')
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
    flutter = ROOT/'.toolchains/flutter/bin/cache/artifacts/engine/android-arm64/flutter.jar'
    tool_inputs = [flutter,android,*compiler,*[build/n for n in ['aapt2','d8','zipalign','apksigner']],java/'bin/java',java/'bin/javac',java/'bin/keytool']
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
        codec = folder/'flutter-codec.jar'
        state['codec'] = codec_classes(flutter,codec)
        classes = folder / 'classes'; classes.mkdir(mode=0o700)
        dex = folder / 'dex'; dex.mkdir(mode=0o700)
        command('javac', [java / 'bin/javac', '-J-Xmx96m', '-source', '17', '-target', '17',
                '-encoding', 'UTF-8', '-cp', android, '-d', classes,
                *[path for name, path in files.items() if name.endswith('.java')]])
        kotlin = folder / 'kotlin'; kotlin.mkdir()
        command('kotlin',[java/'bin/java','-Xmx384m','-XX:ActiveProcessorCount=2','-cp',':'.join(map(str,compiler)),
            'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-jvm-target','17',
            '-classpath',':'.join(map(str,[android,classes,std,annotation,codec])),'-d',kotlin,
            *[p for n,p in files.items() if n.endswith('.kt')]],timeout=90)
        command('dex', [build / 'd8', '--lib', android, '--min-api', '30',
                        '--output', dex, *sorted(classes.rglob('*.class')),*sorted(kotlin.rglob('*.class')),std,codec])
        unsigned = folder / 'unsigned.apk'; aligned = folder / 'aligned.apk'; signed = folder / 'probe.apk'
        command('package', [build / 'aapt2', 'link', '-I', android, '--manifest',
                             manifest, '-o', unsigned])
        with zipfile.ZipFile(unsigned, 'a') as apk:
            for path in dex.glob('classes*.dex'): apk.write(path,path.name)
            for name,path in libraries.items(): apk.write(path,'lib/arm64-v8a/'+name)
        command('align', [build / 'zipalign', '-f', '4', unsigned, aligned])
        key = folder / 'ephemeral-public-probe.p12'
        # Public development-only password; no production signing identity.
        command('test-signing', [java / 'bin/keytool', '-genkeypair', '-keystore', key,
                '-storetype', 'PKCS12', '-alias', 'probe', '-keyalg', 'RSA', '-keysize', '2048',
                '-validity', '2', '-dname', 'CN=DocSafe Generated Bridge Probe',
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
        if manifest.read_text() != (source/'AndroidManifest.xml').read_text().replace('__PROBE_PACKAGE__',package):
            raise RuntimeError('Generated manifest differs')
        if sha(codec) != state['codec']['jar_sha256']: raise RuntimeError('Codec jar changed')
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
