#!/usr/bin/env python3
"""Finite actual offline Gradle configuration gate; invoke from PRIMARY resource_job.
No compilation, installation, device authentication or application capacity acceptance.
"""
import base64
import datetime
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import time
from resource_job import inherited_lease_fd

ROOT = Path(__file__).resolve().parents[1]
FLAG = 'DOCSAFE_PAGED_STORAGE_PILOT'
SOURCE = 'DOCSAFE_SOURCE_PILOT=true'
TARGET = 'lib/enrolled_wallet_main.dart'
INVALID = 'Invalid paged storage pilot configuration'
ENTRY = 'Paged storage pilot requires the explicit source-pilot wallet target'
DEBUG = 'Paged storage pilot is debug-only'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def group_members(group):
    output = subprocess.run(['/bin/ps', '-axo', 'pid=,pgid='], capture_output=True, text=True, timeout=5)
    if output.returncode:
        raise RuntimeError('Cannot observe owned Gradle process group')
    return [int(row.split()[0]) for row in output.stdout.splitlines()
            if len(row.split()) == 2 and row.split()[1] == str(group)]


def stop_group(process):
    group = process.pid
    try:
        os.killpg(group, signal.SIGTERM)
    except ProcessLookupError:
        pass
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        if not group_members(group):
            break
        time.sleep(.1)
    else:
        try:
            os.killpg(group, signal.SIGKILL)
        except ProcessLookupError:
            pass
    process.wait(timeout=5)
    return not group_members(group)


def main():
    lease = inherited_lease_fd()
    folder = ROOT / '.local/verification' / ('paged-app-pilot-' + datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    folder.mkdir(mode=0o700)
    # Read real AGP configuration through an external init script. No source edits
    # or synthetic reimplementation of the Kotlin boolean parser are involved.
    init = folder / 'observe.init.gradle'
    init.write_text('''gradle.projectsEvaluated {
    def applicationRoot = new File(__APPLICATION_ROOT__).canonicalFile
    def flutterIncludedRoot = new File(__FLUTTER_INCLUDED_ROOT__).canonicalFile
    def observedRoot = gradle.rootProject.projectDir.canonicalFile
    if (observedRoot == flutterIncludedRoot) {
        if (gradle.rootProject.findProject(':app') != null) throw new GradleException('Unexpected application in Flutter included build')
        println('PAGED_INCLUDED_BUILD ' + observedRoot.path)
    } else {
    if (observedRoot != applicationRoot) throw new GradleException('Unexpected observed Gradle root: ' + observedRoot)
    def app = gradle.rootProject.project(':app') // Missing app is a hard failure.
    def android = app.extensions.getByName('android')
    def flag = 'DOCSAFE_PAGED_STORAGE_PILOT'
    def valueFor = { name ->
        def field = android.buildTypes.getByName(name).buildConfigFields.get(flag)
        if (field == null) field = android.defaultConfig.buildConfigFields.get(flag)
        return field?.value
    }
    println('PAGED_CONFIGURATION ' + groovy.json.JsonOutput.toJson([
        debug: valueFor('debug'), release: valueFor('release'), application_root: observedRoot.path]))
    }
}
'''.replace('__APPLICATION_ROOT__', json.dumps(str(ROOT/'apps/docorg/android')))
   .replace('__FLUTTER_INCLUDED_ROOT__', json.dumps(str(ROOT/'.toolchains/flutter/packages/flutter_tools/gradle'))))
    sources = [ROOT / p for p in [
        'apps/docorg/android/app/build.gradle.kts', 'apps/docorg/android/gradle.properties',
        'apps/docorg/android/settings.gradle.kts', 'apps/docorg/android/gradle/wrapper/gradle-wrapper.properties',
        'apps/docorg/lib/enrolled_wallet_main.dart', 'apps/docorg/lib/dev/wallet_creation_page.dart',
        'packages/vault_crypto/lib/experimental_wallet_controller.dart',
        'packages/vault_crypto/lib/experimental_wallet_creation.dart',
        'packages/vault_crypto/test/experimental_paged_controller_pilot_test.dart']]
    sources.append(Path(__file__).resolve())
    state = {'status': 'RUNNING', 'scope': __doc__, 'cwd': str(ROOT),
        'head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
        'source_sha256_before': {str(p.relative_to(ROOT)): sha(p) for p in sources},
        'init_sha256': sha(init), 'cases': [], 'deadline_seconds': 900,
        'limitations': ['Offline Gradle configuration/dry-run only; task graph inspected by actual build guards',
            'No Dart compile, controller/creation runtime, native artifact integrity, installed APK or release certification',
            'Controller runtime tests and physical source/index pilot acceptance are separate gates']}
    env = dict(os.environ, JAVA_HOME=str(ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home'),
        ANDROID_HOME=str(ROOT / '.toolchains/android-sdk'), ANDROID_SDK_ROOT=str(ROOT / '.toolchains/android-sdk'),
        GRADLE_USER_HOME=str(ROOT / '.toolchains/gradle-cache'))
    # All refusals must fail for the exact paged guard, rather than unrelated setup.
    cases = [
        ('absent-default', ':app:help', 'lib/main.dart', [], None, 'false'),
        ('explicit-false', ':app:help', 'lib/main.dart', [FLAG+'=false'], None, 'false'),
        ('explicit-true', ':app:help', TARGET, [SOURCE, FLAG+'=true'], None, 'true'),
        ('paged-plus-index', ':app:help', TARGET, [SOURCE, FLAG+'=true', 'DOCSAFE_PERSISTENT_INDEX_PILOT=true'], None, 'true'),
        ('malformed-case', ':app:help', TARGET, [SOURCE, FLAG+'=TRUE'], INVALID, None),
        ('malformed-empty', ':app:help', TARGET, [SOURCE, FLAG+'='], INVALID, None),
        ('malformed-whitespace', ':app:help', TARGET, [SOURCE, FLAG+'=true '], INVALID, None),
        ('duplicate-conflict', ':app:help', TARGET, [SOURCE, FLAG+'=true', FLAG+'=false'], INVALID, None),
        ('duplicate-identical', ':app:help', TARGET, [SOURCE, FLAG+'=true', FLAG+'=true'], INVALID, None),
        ('wrong-entry', ':app:help', 'lib/main.dart', [SOURCE, FLAG+'=true'], ENTRY, None),
        ('missing-source', ':app:help', TARGET, [FLAG+'=true'], ENTRY, None),
        ('false-source', ':app:help', TARGET, ['DOCSAFE_SOURCE_PILOT=false', FLAG+'=true'], ENTRY, None),
        ('release', ':app:assembleRelease', TARGET, [SOURCE, FLAG+'=true'], DEBUG, None),
        ('profile', ':app:assembleProfile', TARGET, [SOURCE, FLAG+'=true'], DEBUG, None),
        ('aggregate-assemble', ':app:assemble', TARGET, [SOURCE, FLAG+'=true'], DEBUG, None),
    ]
    started, active = time.monotonic(), None
    try:
        for name, task, target, values, refusal, wanted in cases:
            encoded = ','.join(base64.b64encode(value.encode()).decode() for value in values)
            command = ['./gradlew', '--offline', '--no-daemon', '--max-workers=1', '--dry-run', '--console=plain',
                '-Dorg.gradle.jvmargs=-Xmx512m -XX:MaxMetaspaceSize=256m -XX:ActiveProcessorCount=1',
                '--init-script', str(init), task, '-Pflutter.androidSdkRoot='+str(ROOT/'.toolchains/android-sdk'),
                '-Pflutter.installedNdkVersions=28.2.13676358', '-Ptarget-platform=android-arm64',
                '-Ptarget='+target, '-Pdart-defines='+encoded]
            record = {'name': name, 'command': command, 'expected_refusal': refusal, 'status': 'RUNNING'}
            state['cases'].append(record)
            remaining = 900 - (time.monotonic()-started)
            if remaining <= 0:
                raise TimeoutError('900s total gate deadline')
            with (folder/(name+'.log')).open('w') as output:
                active = subprocess.Popen(command, cwd=ROOT/'apps/docorg/android', env=env, stdout=output,
                    stderr=subprocess.STDOUT, pass_fds=(lease,), start_new_session=True)
                record['pid'] = record['pgid'] = active.pid
                try:
                    record['exit'] = active.wait(timeout=min(120, remaining))
                except subprocess.TimeoutExpired:
                    record['status'] = 'FAIL_TIMEOUT'
                    raise
            # Gradle single-use daemon may need a brief terminal join after wrapper.
            close_deadline = time.monotonic()+5
            while group_members(active.pid) and time.monotonic() < close_deadline:
                time.sleep(.1)
            record['group_closed'] = not group_members(active.pid)
            if not record['group_closed']:
                raise RuntimeError(name+': Gradle descendants remain')
            active = None
            text = (folder/(name+'.log')).read_text()
            if refusal is not None:
                passed = record['exit'] != 0 and refusal in text
            else:
                markers = [line.split('PAGED_CONFIGURATION ', 1)[1] for line in text.splitlines()
                           if line.startswith('PAGED_CONFIGURATION ')]
                configured = json.loads(markers[0]) if len(markers) == 1 else None
                record['actual_configuration'] = configured
                passed = record['exit'] == 0 and configured == {'debug': wanted, 'release': 'false', 'application_root': str(ROOT/'apps/docorg/android')}
            record['status'] = 'PASS' if passed else 'FAIL'
            print(name, record['status'], flush=True)
            if not passed:
                raise RuntimeError('Guard expectation failed: '+name)
        state['status'] = 'PASS_GRADLE_CONFIGURATION_ONLY'
    except Exception as error:
        state['status'] = 'FAIL'
        state['error'] = type(error).__name__+': '+str(error)
    finally:
        if active is not None:
            state['owned_group_cleanup_verified'] = stop_group(active)
            if not state['owned_group_cleanup_verified']:
                state['status'] = 'BLOCKED_OWNED_SHUTDOWN_UNVERIFIED'
        state['source_sha256_after'] = {str(p.relative_to(ROOT)): sha(p) for p in sources}
        state['source_unchanged'] = state['source_sha256_before'] == state['source_sha256_after']
        if not state['source_unchanged']:
            state['status'] = 'FAIL_SOURCE_CHANGED'
        state['elapsed_seconds'] = time.monotonic()-started
        (folder/'report.json').write_text(json.dumps(state, indent=2)+'\n')
        print(state['status'], folder, flush=True)
    return 0 if state['status'] == 'PASS_GRADLE_CONFIGURATION_ONLY' else 1


if __name__ == '__main__':
    raise SystemExit(main())
