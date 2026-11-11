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
OWNED_PINS = {
    'owned-arm64-proof': 'e2602d41519d6cc09590b669e8b2047d98b1e114a8f053fd859226f78f3827bd',
    'libdocsafe_index_reference.so': 'e8c008d8a652f10cfe4b102f2596cee7acbfa76af642f263e0d26b447a4892dd',
    'libsodium.so': '62d06c4c5a202dc571688ad03f7d0c5104ba8038eeba1921053808ab3d36d6db',
}
ENTROPY_FAULT_PINS = {**OWNED_PINS,
    'entropy-arm64-proof': '40017885e75a574c80879f5ce8de1353c1abca5378824664091c394dce27227a',
}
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


def reference_inputs(build_report, owned_source=False, entropy_faults=False):
    if entropy_faults and not owned_source:
        raise RuntimeError('Entropy faults require owned-source profile')
    if ROOT not in build_report.parents or build_report.stat().st_size > (262144 if owned_source else 65536):
        raise RuntimeError('Build report scope/bounds')
    built = json.loads(build_report.read_text())
    if built['status'] != 'BUILT_NOT_RUNTIME_ADMITTED':
        raise RuntimeError('Expected standalone fixture build')
    if owned_source:
        rows = built['artifacts']
        pins = ENTROPY_FAULT_PINS if entropy_faults else OWNED_PINS
        if (len(rows) != len(pins) or {Path(row['path']).name for row in rows} != set(pins) or
                built.get('source_count') != 418 or built.get('excluded_fallback_symbol_defined') is not False or
                built.get('exported_functions') != ['docsafe_generated_index_probe']):
            raise RuntimeError('Expected reviewed owned source build')
        original = {Path(row['path']).name: ROOT / row['path'] for row in rows}
        allowed = (ROOT / '.toolchains/libtomcrypt-reference').resolve()
        inputs = {'android-arm64-proof': original['owned-arm64-proof'],
                  **{name: path for name, path in original.items() if name != 'owned-arm64-proof'}}
        expected = {'android-arm64-proof': pins['owned-arm64-proof'],
                    **{name: value for name, value in pins.items() if name != 'owned-arm64-proof'}}
        banner = 'PASS_SQLCIPHER_OWNED_REFERENCE groups=6'
    else:
        inputs = {'android-arm64-proof': ROOT / built['binary'], 'libsqlcipher.so': ROOT / built['library']}
        expected = {'android-arm64-proof': BINARY_SHA, 'libsqlcipher.so': LIBRARY_SHA}
        allowed = (ROOT / '.toolchains/sqlcipher-android-reference').resolve()
        banner = 'PASS_SQLCIPHER_ANDROID_REFERENCE groups=6'
    if any(allowed not in path.resolve().parents for path in inputs.values()):
        raise RuntimeError('Reference path scope')
    if any(path.is_symlink() or not path.is_file() or path.stat().st_size > 16777216 or
           sha(path) != expected[name] for name, path in inputs.items()):
        raise RuntimeError('Reference artifact pin mismatch')
    return inputs, expected, banner


def entropy_fault_outcome(phase, code, output):
    if phase not in ('before', 'after'):
        raise RuntimeError('Unknown entropy fault phase')
    first = ('READY_ENTROPY_BEFORE_INITIALIZATION' if phase == 'before' else
             'READY_ENTROPY_AFTER_BASELINE')
    lines = output.strip().splitlines()
    if code == 77 and lines == [first, 'NOT_RUN_ENTROPY_FILTER_SETUP']:
        return 'NOT_RUN'
    if code != 86 or lines != [first, 'VERIFIED_ENTROPY_OS_DENIALS', 'ENTER_ENTROPY_ADAPTER']:
        raise RuntimeError('Entropy fault exit/ordered marker mismatch')
    return 'PASS'


class EntropyFaultUnavailable(RuntimeError):
    pass


def main():
    lease = inherited_lease_fd()
    entropy_faults = len(sys.argv) == 3 and sys.argv[1] == '--entropy-faults'
    owned_source = entropy_faults or (len(sys.argv) == 3 and sys.argv[1] == '--owned-source')
    if not owned_source and len(sys.argv) != 2:
        raise SystemExit('Pass [--owned-source | --entropy-faults] reviewed Android build report')
    build_report = Path(sys.argv[2] if owned_source else sys.argv[1]).resolve(strict=True)
    inputs, expected, banner = reference_inputs(build_report, owned_source, entropy_faults)
    binary_sha = expected['android-arm64-proof']
    executables = {'android-arm64-proof'} | ({'entropy-arm64-proof'} if entropy_faults else set())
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
    marker.write_text(nonce + ':' + binary_sha)
    report = host / 'report.json'
    state = {
        'status': 'PENDING', 'scope': 'Standalone public native DB fixtures, not wallet/JNI admission',
        'serial': SERIAL, 'avd': AVD, 'build_report': str(build_report.relative_to(ROOT)),
        'binary_sha256': binary_sha,
        'reference_profile': 'entropy-faults' if entropy_faults else 'owned-source' if owned_source else 'vendor-artifact',
        'input_sha256': expected,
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
        for target, local in {'.owner': marker, **inputs}.items():
            check_device()
            adb('push', str(local), remote + '/' + target)
        owned_shell('chmod', '700', *[remote + '/' + name for name in sorted(executables)])
        owned_shell('chmod', '600', remote + '/.owner',
                    *[remote + '/' + name for name in inputs if name not in executables])
        for name, digest in expected.items():
            if owned_shell('sha256sum', remote + '/' + name).split()[0] != digest:
                raise RuntimeError('Guest reference artifact mismatch')
        print('Owned AVD ready; starting public native reference', flush=True)
        check_device()
        if entropy_faults:
            state['entropy_fault_checks'] = []
            for phase in ['before', 'after']:
                check_device()
                code, output = adb('shell', shlex.join([
                    'env', 'LD_BIND_NOW=1', 'LD_LIBRARY_PATH=' + remote,
                    remote + '/entropy-arm64-proof', phase]), allow_failure=True, timeout=20)
                outcome = entropy_fault_outcome(phase, code, output)
                state['entropy_fault_checks'].append({'phase': phase, 'exit': code,
                                                      'outcome': outcome, 'markers': output.splitlines()})
                atomic_json(report, state)
                if outcome == 'NOT_RUN':
                    raise EntropyFaultUnavailable('Filter unavailable; retain owned fixture for reconciliation')
                if owned_shell('find', remote + '/fixtures', '-mindepth', '1', '-maxdepth', '1'):
                    raise RuntimeError('Entropy-only test unexpectedly created fixture output')
            state['os_entropy_fault_groups_verified'] = 2
        result = shell('env', 'LD_LIBRARY_PATH=' + remote,
                       remote + '/android-arm64-proof', remote + '/fixtures', timeout=30)
        state['native_result'] = result
        if banner not in result:
            raise RuntimeError('Native reference result missing')
        expected_paths = {remote + '/' + name for name in [
            '.owner', *inputs, 'fixtures', 'fixtures/healthy.db', 'fixtures/altered.db']}
        observed = set(owned_shell('find', remote, '-mindepth', '1', '-maxdepth', '3').splitlines())
        if observed != expected_paths:
            raise RuntimeError('Unexpected guest fixture namespace')
        for path in sorted(expected_paths | {remote}):
            directory = path in {remote, remote + '/fixtures'}
            fields = owned_shell('stat', '-c', '%F:%u:%a:%s', path).split(':')
            kind = 'directory' if directory else 'regular file'
            mode = '700' if directory or Path(path).name in executables else '600'
            if len(fields) != 4 or fields[:3] != [kind, '2000', mode]:
                raise RuntimeError('Guest fixture type/owner mismatch')
            expected_size = (inputs[Path(path).name].stat().st_size if Path(path).name in inputs else
                             97 if path.endswith('/.owner') else 8192)
            if not directory and fields[3] != str(expected_size):
                raise RuntimeError('Guest fixture length mismatch before pull')
        for name in ['.owner', 'fixtures/healthy.db', 'fixtures/altered.db']:
            check_device()
            adb('pull', remote + '/' + name, str(host / Path(name).name))
        if (host / '.owner').read_text() != nonce + ':' + binary_sha:
            raise RuntimeError('Guest owner marker mismatch')
        healthy, altered = (host / 'healthy.db').read_bytes(), (host / 'altered.db').read_bytes()
        if (len(healthy) != 8192 or len(altered) != 8192 or
                [i for i, pair in enumerate(zip(healthy, altered)) if pair[0] != pair[1]] != [128] or
                any(b'SQLite format 3\x00' in data or b'DocSafe-generated-projection-marker' in data
                    for data in [healthy, altered])):
            raise RuntimeError('Generated output content/shape mismatch')
        state['generated_outputs'] = [{'name': name, 'bytes': (host / name).stat().st_size,
                                       'sha256': sha(host / name)} for name in ['healthy.db', 'altered.db']]
        for name, digest in expected.items():
            if owned_shell('sha256sum', remote + '/' + name).split()[0] != digest:
                raise RuntimeError('Guest reference changed; cleanup retained')
        # C process exited and joined all DB handles; exact namespace verified.
        owned_shell('rm', remote + '/fixtures/healthy.db', remote + '/fixtures/altered.db')
        owned_shell('rmdir', remote + '/fixtures')
        owned_shell('rm', remote + '/.owner', *[remote + '/' + name for name in inputs])
        owned_shell('rmdir', remote)
        owned_shell('sync')
        state['cleanup_required'] = False
        state['native_groups_verified'] = 6
        state['status'] = 'TEARDOWN_PENDING'
    except EntropyFaultUnavailable:
        state['status'] = 'NOT_RUN_ENTROPY_FILTER'
        raise SystemExit(77)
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
