#!/usr/bin/env python3
"""Build a separate public Binder simulation APK. Never installs or opens it.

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


def probe_sources(root):
    folder = root / 'tools/index-worker-proof'
    files = {name: folder / name for name in ['Wire.java', 'IndexWorkerService.java', 'ClientLifeService.java',
             'WorkerProbeActivity.java', 'AndroidManifest.xml']}
    native = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/source'
    files.update({name: native / name for name in ['ExperimentalSourceMetadata.java', 'ExperimentalAndroidSourceMetadata.java']})
    fixture = root / 'tools/source-metadata-proof'
    files.update({name: fixture / name for name in ['MetadataFixtureProvider.java', 'MetadataProbeActivity.java']})
    share = root / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg'
    files.update({name: share / 'share' / name for name in ['ExperimentalShareLease.java', 'ExperimentalShareReadCallback.java', 'ExperimentalShareControl.java']})
    files['ExperimentalPrivateViewBuffer.java'] = share / 'view/ExperimentalPrivateViewBuffer.java'
    files['ShareProbeActivity.java'] = root / 'tools/share-proof/ShareProbeActivity.java'
    files['ShareControlCodecProof.java'] = root / 'tools/share-proof/ShareControlCodecProof.java'
    return files


def main():
    lease = inherited_lease_fd()
    source = ROOT / 'tools/index-worker-proof'
    files = probe_sources(ROOT)
    hashes = {name: sha(path) for name, path in files.items()}
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = ROOT / '.local/verification' / (f'index-worker-build-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    report = folder / 'report.json'
    state = {'status': 'PENDING', 'scope': 'Separate generated Binder/metadata/sealed-buffer API probes only',
             'package': 'dev.docsafe.indexworkerprobe', 'sources': hashes, 'steps': [],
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
    env = {'PATH': str(java / 'bin') + ':/usr/bin:/bin', 'JAVA_HOME': str(java), 'LANG': 'C',
           'JAVA_OPTS': '-Xmx256m',
           'TMPDIR': str(folder), LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}

    def command(name, args, timeout=45):
        log = folder / (name + '.log')
        with log.open('x') as output:
            code = run_leased_process([str(a) for a in args], cwd=folder, env=env,
                                      output=output, lease=lease, timeout=timeout)
        state['steps'].append({'name': name, 'exit': code, 'log': str(log.relative_to(ROOT))})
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
        command('dex', [build / 'd8', '--lib', android, '--min-api', '24',
                        '--output', dex, *sorted(classes.rglob('*.class'))])
        unsigned = folder / 'unsigned.apk'; aligned = folder / 'aligned.apk'; signed = folder / 'probe.apk'
        command('package', [build / 'aapt2', 'link', '-I', android, '--manifest',
                             source / 'AndroidManifest.xml', '-o', unsigned])
        with zipfile.ZipFile(unsigned, 'a') as apk:
            apk.write(dex / 'classes.dex', 'classes.dex')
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
            if any(name.startswith('lib/') for name in apk.namelist()):
                raise RuntimeError('Unexpected native library in Binder simulation')
        if any(sha(files[name]) != digest for name, digest in hashes.items()):
            raise RuntimeError('Probe source changed during build')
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
