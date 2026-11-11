#!/usr/bin/env python3
"""Standalone public-fixture engine check on the owned API35 AVD only.

Owns the entire emulator lifetime under resource_job.py. No app install, CE
unlock, credential access, wallet/root input, hardware claim or real document.
Uncertain outputs are retained; only exact verified generated files are removed.
"""
from pathlib import Path
import datetime
import json
import os
import shlex
import signal
import subprocess
import sys
import time
import uuid

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated

ROOT = Path(__file__).resolve().parents[1]
SERIAL, AVD = 'emulator-5580', 'docsafe-api35'
BINARY_SHA = '99adf51fde4906338ee664dbcc2701458f070c2c6c9acb3170c1cdd9e57e4d58'
LIBRARY_SHA = '46a06f81da976f690c18c79e58f7742a2b1aa144301a35a0bb81ffa32da73756'
SDK = ROOT.parent.parent / 'tripmate/.toolchains/android-sdk'
ADB = ROOT / '.toolchains/android-sdk/platform-tools/adb'


def atomic_json(path, value):
    temporary = path.with_name(path.name + '.' + uuid.uuid4().hex + '.tmp')
    with temporary.open('x') as output:
        output.write(json.dumps(value, indent=2) + '\n')
        output.flush()
        os.fsync(output.fileno())
    os.replace(temporary, path)
    directory = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(directory)
    finally:
        os.close(directory)


def main():
    lease = inherited_lease_fd()
    if len(sys.argv) != 2:
        raise SystemExit('Pass the reviewed standalone Android build report')
    build_report = Path(sys.argv[1]).resolve(strict=True)
    if ROOT not in build_report.parents or build_report.stat().st_size > 65536:
        raise RuntimeError('Build report scope/bounds')
    built = json.loads(build_report.read_text())
    if built['status'] != 'BUILT_NOT_RUNTIME_ADMITTED':
        raise RuntimeError('Expected standalone fixture build')
    binary, library = ROOT / built['binary'], ROOT / built['library']
    allowed = (ROOT / '.toolchains/sqlcipher-android-reference').resolve()
    if any(allowed not in path.resolve().parents for path in [binary, library]):
        raise RuntimeError('Reference path scope')
    if sha(binary) != BINARY_SHA or sha(library) != LIBRARY_SHA:
        raise RuntimeError('Reference artifact pin mismatch')
    awake_path = ROOT / '.local/verification/docsafe-emulator-awake.json'
    awake = json.loads(awake_path.read_text())
    if (awake.get('serial') != SERIAL or awake.get('avd') != AVD or
            awake.get('restore_required') is not False or awake.get('previous') != '1'):
        raise RuntimeError('Owned emulator awake baseline requires reconciliation')
    identity = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + f'-{os.getpid()}'
    host = ROOT / '.local/verification' / ('sqlcipher-emulator-' + identity)
    host.mkdir(mode=0o700)
    nonce = uuid.uuid4().hex
    remote = '/data/local/tmp/docsafe-sqlcipher-native-' + nonce
    marker = host / '.owner'
    marker.write_text(nonce + ':' + BINARY_SHA)
    report = host / 'report.json'
    state = {
        'status': 'PENDING', 'scope': 'Standalone public native DB fixtures, not wallet/JNI admission',
        'serial': SERIAL, 'avd': AVD, 'build_report': str(build_report.relative_to(ROOT)),
        'binary_sha256': BINARY_SHA, 'library_sha256': LIBRARY_SHA,
        'remote': remote, 'cleanup_required': False, 'awake_restore_required': False,
        'app_key_credential_provider_hardware_ios_and_16k_runtime': 'NOT_RUN', 'steps': [],
    }
    with report.open('x') as output:
        json.dump(state, output)
    env = {'PATH': '/usr/bin:/bin:/usr/sbin:/sbin', 'LANG': 'C', 'LC_ALL': 'C',
           'ANDROID_AVD_HOME': str(ROOT / '.local/android-avd'),
           'ANDROID_USER_HOME': str(ROOT / '.local/android-user'),
           'ANDROID_EMULATOR_HOME': str(ROOT / '.local/android-user'),
           'ANDROID_HOME': str(SDK), 'ANDROID_SDK_ROOT': str(SDK),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    if 'HOME' in os.environ:
        env['HOME'] = os.environ['HOME']
    emulator = None
    emulator_log = None
    sequence = 0
    validated = False

    def adb(*args, allow_failure=False, timeout=20):
        nonlocal sequence
        sequence += 1
        log = host / f'adb-{sequence:03}.log'
        with log.open('x') as output:
            code = run_leased_process([str(ADB), '-s', SERIAL, *args], cwd=host,
                env=env, output=output, lease=lease, timeout=timeout)
        text = log.read_text()
        if len(text) > 65536:
            raise RuntimeError('ADB response bound')
        state['steps'].append({'argv': list(args), 'exit': code, 'log': str(log.relative_to(ROOT))})
        if code and not allow_failure:
            raise RuntimeError('Owned emulator command failed; see retained log')
        return code, text.strip()

    def shell(*args, **kwargs):
        return adb('shell', shlex.join(args), **kwargs)[1]

    def check_device():
        if emulator is None or emulator.poll() is not None:
            raise RuntimeError('Owned emulator process is not running')
        if (adb('emu', 'avd', 'name')[1].splitlines() != [AVD, 'OK'] or
                shell('getprop', 'ro.kernel.qemu') != '1' or
                shell('getprop', 'ro.build.version.sdk') != '35' or
                shell('getprop', 'ro.product.cpu.abi') != 'arm64-v8a'):
            raise RuntimeError('Owned AVD/QEMU/API/ABI identity mismatch')

    def owned_shell(*args):
        check_device()
        return shell(*args)

    previous_handler = signal.signal(signal.SIGTERM, terminated)
    try:
        code, missing = adb('get-state', allow_failure=True)
        if code == 0 or 'not found' not in missing:
            raise RuntimeError('Reserved emulator serial is already present/uncertain')
        # Retain restoration ownership before a boot can alter guest settings.
        state['awake_restore_required'] = True
        awake['restore_required'] = True
        atomic_json(awake_path, awake)
        atomic_json(report, state)
        emulator_log = (host / 'emulator.log').open('x')
        emulator = subprocess.Popen([str(SDK / 'emulator/emulator'), '-avd', AVD,
            '-port', '5580', '-no-window', '-no-audio', '-no-boot-anim',
            '-no-snapshot', '-memory', '2048', '-cores', '2', '-gpu', 'swiftshader_indirect'],
            env=env, cwd=ROOT, stdin=subprocess.DEVNULL, stdout=emulator_log,
            stderr=subprocess.STDOUT, start_new_session=True, pass_fds=(lease,))
        deadline = time.monotonic() + 180
        while True:
            if emulator.poll() is not None:
                raise RuntimeError('Owned emulator exited during boot')
            code, boot = adb('shell', 'getprop sys.boot_completed', allow_failure=True, timeout=10)
            if code == 0 and boot == '1':
                break
            if time.monotonic() >= deadline:
                raise RuntimeError('Owned emulator boot deadline')
            time.sleep(1)
        check_device()
        validated = True
        state['awake_observed_after_boot'] = shell('settings', 'get', 'global', 'stay_on_while_plugged_in')
        state['page_size'] = shell('getconf', 'PAGE_SIZE')
        state['device_fingerprint'] = shell('getprop', 'ro.build.fingerprint')
        pending = owned_shell('find', '/data/local/tmp', '-maxdepth', '1', '-name', 'docsafe-sqlcipher-native-*')
        if pending:
            raise RuntimeError('Earlier generated engine fixture requires reconciliation')
        state['cleanup_required'] = True
        atomic_json(report, state)
        owned_shell('mkdir', '-m', '700', remote)
        owned_shell('mkdir', '-m', '700', remote + '/fixtures')
        for local, target in [(marker, '.owner'), (binary, 'android-arm64-proof'), (library, 'libsqlcipher.so')]:
            check_device()
            adb('push', str(local), remote + '/' + target)
        owned_shell('chmod', '700', remote + '/android-arm64-proof')
        owned_shell('chmod', '600', remote + '/.owner', remote + '/libsqlcipher.so')
        for name, expected in [('android-arm64-proof', BINARY_SHA), ('libsqlcipher.so', LIBRARY_SHA)]:
            if owned_shell('sha256sum', remote + '/' + name).split()[0] != expected:
                raise RuntimeError('Guest reference artifact mismatch')
        print('Owned AVD ready; starting public native reference', flush=True)
        check_device()
        result = shell('env', 'LD_LIBRARY_PATH=' + remote,
                       remote + '/android-arm64-proof', remote + '/fixtures', timeout=30)
        state['native_result'] = result
        if 'PASS_SQLCIPHER_ANDROID_REFERENCE groups=6' not in result:
            raise RuntimeError('Native reference result missing')
        expected_paths = {remote + '/' + name for name in [
            '.owner', 'android-arm64-proof', 'libsqlcipher.so', 'fixtures',
            'fixtures/healthy.db', 'fixtures/altered.db']}
        observed = set(owned_shell('find', remote, '-mindepth', '1', '-maxdepth', '3').splitlines())
        if observed != expected_paths:
            raise RuntimeError('Unexpected guest fixture namespace')
        for path in sorted(expected_paths | {remote}):
            directory = path in {remote, remote + '/fixtures'}
            fields = owned_shell('stat', '-c', '%F:%u:%a:%s', path).split(':')
            kind = 'directory' if directory else 'regular file'
            mode = '700' if directory or path.endswith('/android-arm64-proof') else '600'
            if len(fields) != 4 or fields[:3] != [kind, '2000', mode]:
                raise RuntimeError('Guest fixture type/owner mismatch')
            expected_size = (binary.stat().st_size if path.endswith('/android-arm64-proof') else
                             library.stat().st_size if path.endswith('/libsqlcipher.so') else
                             97 if path.endswith('/.owner') else 8192)
            if not directory and fields[3] != str(expected_size):
                raise RuntimeError('Guest fixture length mismatch before pull')
        for name in ['.owner', 'fixtures/healthy.db', 'fixtures/altered.db']:
            check_device()
            adb('pull', remote + '/' + name, str(host / Path(name).name))
        if (host / '.owner').read_text() != nonce + ':' + BINARY_SHA:
            raise RuntimeError('Guest owner marker mismatch')
        healthy, altered = (host / 'healthy.db').read_bytes(), (host / 'altered.db').read_bytes()
        if (len(healthy) != 8192 or len(altered) != 8192 or
                [i for i, pair in enumerate(zip(healthy, altered)) if pair[0] != pair[1]] != [128] or
                any(b'SQLite format 3\x00' in data or b'DocSafe-generated-projection-marker' in data
                    for data in [healthy, altered])):
            raise RuntimeError('Generated output content/shape mismatch')
        state['generated_outputs'] = [{'name': name, 'bytes': (host / name).stat().st_size,
                                       'sha256': sha(host / name)} for name in ['healthy.db', 'altered.db']]
        for name, expected in [('android-arm64-proof', BINARY_SHA), ('libsqlcipher.so', LIBRARY_SHA)]:
            if owned_shell('sha256sum', remote + '/' + name).split()[0] != expected:
                raise RuntimeError('Guest reference changed; cleanup retained')
        # C process exited and joined all DB handles; exact namespace verified.
        owned_shell('rm', remote + '/fixtures/healthy.db', remote + '/fixtures/altered.db')
        owned_shell('rmdir', remote + '/fixtures')
        owned_shell('rm', remote + '/.owner', remote + '/android-arm64-proof', remote + '/libsqlcipher.so')
        owned_shell('rmdir', remote)
        owned_shell('sync')
        state['cleanup_required'] = False
        state['native_groups_verified'] = 6
        state['status'] = 'TEARDOWN_PENDING'
    except BaseException as error:
        state['status'] = 'FAIL'
        state['failure_type'] = type(error).__name__
        raise
    finally:
        try:
            if emulator is not None and emulator.poll() is None:
                if validated:
                    check_device()
                    owned_shell('settings', 'put', 'global', 'stay_on_while_plugged_in', awake['previous'])
                    if owned_shell('settings', 'get', 'global', 'stay_on_while_plugged_in') != awake['previous']:
                        raise RuntimeError('Awake restore unacknowledged')
                    owned_shell('sync')
                    awake['restore_required'] = False
                    atomic_json(awake_path, awake)
                    state['awake_restore_required'] = False
                    atomic_json(report, state)
                    check_device()
                    adb('emu', 'kill')
                try:
                    emulator.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    os.killpg(emulator.pid, signal.SIGKILL)
                    emulator.wait()
                state['owned_emulator_stopped'] = True
            elif emulator is not None:
                emulator.wait()
                state['owned_emulator_stopped'] = True
        except BaseException as error:
            state['status'] = 'FAIL'
            state['shutdown_failure_type'] = type(error).__name__
            if emulator is not None and emulator.poll() is None:
                os.killpg(emulator.pid, signal.SIGKILL)
                emulator.wait()
        finally:
            if emulator_log is not None:
                emulator_log.close()
            if state['status'] == 'TEARDOWN_PENDING':
                if (state['cleanup_required'] or state['awake_restore_required'] or
                        not state.get('owned_emulator_stopped')):
                    state['status'] = 'FAIL'
                    state['shutdown_failure_type'] = 'IncompleteOwnedTeardown'
                else:
                    state['status'] = 'PASS_STANDALONE_NOT_ADMITTED'
            atomic_json(report, state)
            signal.signal(signal.SIGTERM, previous_handler)
            print(state['status'], str(report.relative_to(ROOT)), flush=True)
        if state['status'] != 'PASS_STANDALONE_NOT_ADMITTED' and sys.exc_info()[0] is None:
            raise RuntimeError('Owned emulator cleanup did not finish')


if __name__ == '__main__':
    main()
