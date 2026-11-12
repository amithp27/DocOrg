#!/usr/bin/env python3
"""Run only the pinned disposable Binder probe on DocSafe's owned API35 AVD.

Full emulator lifetime holds the shared lease. No CE unlock, main-app data,
wallet keys, phone, external account or permissions. Uncertain installs and
cleanup are retained; a terminal PASS requires verified probe removal and join.
"""
from pathlib import Path, PurePosixPath
import datetime
import json
import os
import re
import shlex
import signal
import subprocess
import sys
import time
import uuid

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated
from probe_sqlcipher_owned_emulator import atomic_json, ROOT, SERIAL, AVD, SDK, ADB
from build_index_worker_probe import probe_sources

PACKAGE = 'dev.docsafe.indexworkerprobe'
APK_SHA = 'dbcade6324a4e3d56da32659ff8294d2d39a880ed439cb5cb10ffaba717d9dbb'


def package_present(code, output):
    if code != 0:
        raise RuntimeError('Package listing failed; absence is unknown')
    lines = output.strip().splitlines()
    if not lines:
        return False
    if lines != ['package:' + PACKAGE]:
        raise RuntimeError('Unexpected filtered package listing')
    return True


def probe_processes(code, output):
    lines = output.strip().splitlines()
    if code != 0 or not lines or lines[0].strip() != 'NAME':
        raise RuntimeError('Process listing failed; absence is unknown')
    names = [line.strip() for line in lines[1:]]
    if 'init' not in names or any(not name for name in names):
        raise RuntimeError('Incomplete process listing')
    return sorted(name for name in names if name == PACKAGE or name.startswith(PACKAGE + ':'))


def package_uid(code, output):
    match = re.fullmatch(r'package:' + re.escape(PACKAGE) + r' uid:([0-9]+)', output.strip())
    if code != 0 or match is None or not 10000 <= int(match[1]) < 20000:
        raise RuntimeError('Generated probe UID listing unavailable')
    return int(match[1])


def logged_result(code, output, nonce):
    if code != 0:
        raise RuntimeError('Public UID-filtered diagnostic transport failed')
    matches = []
    for line in output.splitlines():
        if not line.startswith('{'):
            continue
        value = json.loads(line)
        if isinstance(value, dict) and value.get('run_nonce') == nonce:
            matches.append(value)
    if len(matches) > 1:
        raise RuntimeError('Duplicate generated result; refuse ambiguity')
    return matches[0] if matches else None


def load_build(path):
    allowed = (ROOT / '.local/verification').resolve()
    if allowed not in path.resolve().parents or path.stat().st_size > 65536:
        raise RuntimeError('Probe build report scope/bounds')
    built = json.loads(path.read_text())
    if built.get('status') != 'BUILT_NOT_RUNTIME_ADMITTED' or built.get('package') != PACKAGE:
        raise RuntimeError('Expected separate generated probe build')
    apk = ROOT / built['apk']
    if (allowed not in apk.resolve().parents or apk.is_symlink() or apk.name != 'probe.apk' or
            not 0 < apk.stat().st_size <= 1048576 or sha(apk) != APK_SHA or
            built.get('apk_sha256') != APK_SHA):
        raise RuntimeError('Probe APK scope/pin mismatch')
    files = probe_sources(ROOT)
    if set(built.get('sources', {})) != set(files) or any(
            sha(path) != built['sources'][name] for name, path in files.items()):
        raise RuntimeError('Probe source differs from reviewed build')
    return apk


def validate_result(value, nonce, metadata=False, share=False):
    if metadata and share:
        raise RuntimeError('Generated API probe scopes cannot be combined')
    expected_status = 'PASS_SHARE_COMPONENTS' if share else 'PASS_SOURCE_METADATA_QUERY' if metadata else 'PASS_BINDER_SIMULATION'
    count = 5 if share else 4 if metadata else 3
    pending = 'pending_proxies' if share else 'pending_queries' if metadata else 'pending_bindings'
    if (value.get('run_nonce') != nonce or value.get('status') != expected_status or
            type(value.get('groups')) is not int or value['groups'] != count or
            type(value.get('assertions')) is not int or value['assertions'] < (30 if metadata else 50) or
            value.get('cleanup_pending') is not False or
            type(value.get(pending)) is not int or value[pending] != 0 or
            value.get('actual_sqlite_jni_keys') != 'NOT_RUN' or value.get('deadline_expired') is not False or
            value.get('phase') != 'complete' or value.get('ownership_model') != 'application-owned' or
            value.get('production_ui_lifecycle') != 'NOT_RUN'):
        raise RuntimeError('Generated Binder result is stale, incomplete or failed')
    if metadata and value.get('real_intake_admitted') is not False:
        raise RuntimeError('Generated metadata result cannot admit real intake')
    if share and (value.get('real_share_admitted') is not False or
                  value.get('actual_provider_and_uri_grants') != 'NOT_RUN' or
                  value.get('private_control_codec') != 'PASS' or
                  value.get('private_control_cross_uid') != 'NOT_RUN'):
        raise RuntimeError('Generated proxy result cannot admit real sharing or URI grants')


def main():
    lease = inherited_lease_fd()
    metadata = len(sys.argv) == 3 and sys.argv[1] == '--metadata'
    share = len(sys.argv) == 3 and sys.argv[1] == '--share'
    if not (metadata or share) and len(sys.argv) != 2:
        raise SystemExit('Pass [--metadata|--share] reviewed generated API APK build report')
    built = Path(sys.argv[2] if metadata or share else sys.argv[1]).resolve(strict=True)
    apk = load_build(built)
    awake_path = ROOT / '.local/verification/docsafe-emulator-awake.json'
    awake = json.loads(awake_path.read_text())
    if (awake.get('serial') != SERIAL or awake.get('avd') != AVD or
            awake.get('previous') != '1' or awake.get('restore_required') is not False):
        raise RuntimeError('Owned awake baseline needs reconciliation')
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    host = ROOT / '.local/verification' / (f'index-worker-emulator-{stamp}-{os.getpid()}')
    host.mkdir(mode=0o700)
    report = host / 'report.json'
    nonce = uuid.uuid4().hex
    state = {'status': 'PENDING', 'scope': 'Generated sealed buffer/proxy only; no provider/grants/app' if share else 'Generated metadata query only' if metadata else 'Generated Binder simulation only; no SQLite/JNI/app keys',
             'serial': SERIAL, 'avd': AVD, 'build_report': str(built.relative_to(ROOT)),
             'apk_sha256': APK_SHA, 'run_nonce': nonce, 'steps': [],
             'package_cleanup_required': False, 'awake_restore_required': False,
             'actual_app_phone_sqlite_jni_and_key_custody': 'NOT_RUN'}
    atomic_json(report, state)
    env = {'PATH': '/usr/bin:/bin:/usr/sbin:/sbin', 'LANG': 'C', 'LC_ALL': 'C',
           'ANDROID_AVD_HOME': str(ROOT / '.local/android-avd'),
           'ANDROID_USER_HOME': str(ROOT / '.local/android-user'),
           'ANDROID_EMULATOR_HOME': str(ROOT / '.local/android-user'),
           'ANDROID_HOME': str(SDK), 'ANDROID_SDK_ROOT': str(SDK),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    if 'HOME' in os.environ:
        env['HOME'] = os.environ['HOME']
    emulator = emulator_log = None
    validated = False
    sequence = 0

    def adb(*args, allow_failure=False, timeout=20):
        nonlocal sequence
        sequence += 1
        log = host / f'adb-{sequence:03d}.log'
        with log.open('x') as output:
            code = run_leased_process([str(ADB), '-s', SERIAL, *args], cwd=host, env=env,
                                      output=output, lease=lease, timeout=timeout)
        text = log.read_text()
        if len(text) > 65536:
            raise RuntimeError('ADB response bound')
        state['steps'].append({'argv': list(args), 'exit': code, 'log': str(log.relative_to(ROOT))})
        if code and not allow_failure:
            raise RuntimeError('Owned probe command failed; see retained log')
        return code, text.strip()

    def shell(*args, **kwargs):
        return adb('shell', shlex.join(args), **kwargs)[1]

    def identity():
        if emulator is None or emulator.poll() is not None:
            raise RuntimeError('Owned emulator is not running')
        if (adb('emu', 'avd', 'name')[1].splitlines() != [AVD, 'OK'] or
                shell('getprop', 'ro.kernel.qemu') != '1' or
                shell('getprop', 'ro.build.version.sdk') != '35' or
                shell('getprop', 'ro.product.cpu.abi') != 'arm64-v8a'):
            raise RuntimeError('Owned emulator identity mismatch')

    def owned(*args, **kwargs):
        identity()
        return shell(*args, **kwargs)

    def owned_result(*args, **kwargs):
        identity()
        return adb('shell', shlex.join(args), **kwargs)

    def installed_pin():
        paths = owned('pm', 'path', PACKAGE).splitlines()
        if len(paths) != 1 or not paths[0].startswith('package:'):
            raise RuntimeError('Installed probe identity is unavailable')
        path = paths[0][8:]
        parsed = PurePosixPath(path)
        if not path.startswith('/data/app/') or parsed.name != 'base.apk' or '..' in parsed.parts:
            raise RuntimeError('Unexpected installed probe path')
        if owned('sha256sum', path).split()[0] != APK_SHA:
            raise RuntimeError('Installed probe pin mismatch; preserve package')
        state['installed_apk_path'] = path

    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        code, missing = adb('get-state', allow_failure=True)
        if code == 0 or 'not found' not in missing:
            raise RuntimeError('Reserved serial already exists or is uncertain')
        state['awake_restore_required'] = True; awake['restore_required'] = True
        atomic_json(awake_path, awake); atomic_json(report, state)
        emulator_log = (host / 'emulator.log').open('x')
        emulator = subprocess.Popen([str(SDK / 'emulator/emulator'), '-avd', AVD, '-port', '5580',
            '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot', '-memory', '2048',
            '-cores', '2', '-gpu', 'swiftshader_indirect'], env=env, cwd=ROOT,
            stdin=subprocess.DEVNULL, stdout=emulator_log, stderr=subprocess.STDOUT,
            start_new_session=True, pass_fds=(lease,))
        deadline = time.monotonic() + 180
        while True:
            if emulator.poll() is not None:
                raise RuntimeError('Owned emulator exited during boot')
            code, text = adb('shell', 'getprop sys.boot_completed', allow_failure=True, timeout=10)
            if code == 0 and text == '1':
                break
            if time.monotonic() >= deadline:
                raise RuntimeError('Owned emulator boot deadline')
            time.sleep(1)
        identity(); validated = True
        state['awake_observed_after_boot'] = owned('settings', 'get', 'global', 'stay_on_while_plugged_in')
        if package_present(*owned_result('pm', 'list', 'packages', '--user', '0', PACKAGE, allow_failure=True)):
            raise RuntimeError('Existing probe preserved; reconcile before installing')
        state['package_cleanup_required'] = True # Before potentially lost install reply.
        atomic_json(report, state)
        identity()
        if adb('install', '--no-streaming', str(apk), timeout=60)[1].splitlines()[-1:] != ['Success']:
            raise RuntimeError('Probe install acknowledgement mismatch')
        installed_pin(); atomic_json(report, state)
        uid = package_uid(*owned_result('pm', 'list', 'packages', '-U', '--user', '0', PACKAGE, allow_failure=True))
        state['probe_uid'] = uid
        if '--uid' not in owned('logcat', '--help'):
            raise RuntimeError('UID-filtered public diagnostic transport unavailable')
        since = owned('date', '+%m-%d %H:%M:%S.000')
        if re.fullmatch(r'[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\.000', since) is None:
            raise RuntimeError('Device diagnostic time is unavailable')
        state['logcat_since'] = since
        atomic_json(report, state)
        activity = '.ShareProbeActivity' if share else '.MetadataProbeActivity' if metadata else '.WorkerProbeActivity'
        tag = 'DocSafeShareProbeResult:I' if share else 'DocSafeMetadataProbeResult:I' if metadata else 'DocSafeWorkerProbeResult:I'
        owned('am', 'start', '--user', '0', '-W', '-n', PACKAGE + '/' + activity,
              '--es', 'run_nonce', nonce)
        print('Owned AVD running generated API probe', flush=True)
        deadline = time.monotonic() + 70
        while True:
            identity()
            code, text = adb('shell', shlex.join(['logcat', '-d', '-T', since, '-b', 'main', '-v', 'raw',
                '--uid=' + str(uid), '-s', tag, '*:S']), allow_failure=True)
            value = logged_result(code, text, nonce)
            if value is not None:
                atomic_json(host / 'public-result.json', value)
                state['result'] = value
                validate_result(value, nonce, metadata, share)
                break
            if time.monotonic() >= deadline:
                raise RuntimeError('Generated Binder result deadline')
            time.sleep(1)
        if load_build(built) != apk:
            raise RuntimeError('Probe build changed during runtime')
        targets = probe_processes(*owned_result('ps', '-A', '-o', 'NAME', allow_failure=True))
        if PACKAGE not in targets:
            raise RuntimeError('Process listing positive control failed')
        state['observed_probe_processes'] = targets
        state['status'] = 'TEST_PASS_TEARDOWN_PENDING'
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        try:
            if emulator is not None and emulator.poll() is None and validated:
                if state['package_cleanup_required']:
                    installed_pin() # Delete only our verified exact APK/package.
                    if state['status'] == 'FAIL' and 'probe_uid' in state and 'logcat_since' in state:
                        owned_result('logcat', '-d', '-T', state['logcat_since'], '-b', 'main,crash', '-v', 'brief',
                            '--uid=' + str(state['probe_uid']), '-s', 'AndroidRuntime:E', '*:S', allow_failure=True)
                    identity()
                    if adb('uninstall', PACKAGE, timeout=30)[1].splitlines()[-1:] != ['Success']:
                        raise RuntimeError('Probe uninstall unacknowledged')
                    if package_present(*owned_result('pm', 'list', 'packages', '--user', '0', PACKAGE, allow_failure=True)):
                        raise RuntimeError('Probe removal not verified')
                    if probe_processes(*owned_result('ps', '-A', '-o', 'NAME', allow_failure=True)):
                        raise RuntimeError('Owned probe processes still present')
                    owned('sync')
                    state['package_cleanup_required'] = False
                    atomic_json(report, state)
                owned('settings', 'put', 'global', 'stay_on_while_plugged_in', awake['previous'])
                if owned('settings', 'get', 'global', 'stay_on_while_plugged_in') != awake['previous']:
                    raise RuntimeError('Awake restoration unacknowledged')
                owned('sync')
                awake['restore_required'] = False; state['awake_restore_required'] = False
                atomic_json(awake_path, awake); atomic_json(report, state)
                identity(); adb('emu', 'kill')
            if emulator is not None:
                try: emulator.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    os.killpg(emulator.pid, signal.SIGKILL); emulator.wait()
                state['owned_emulator_stopped'] = True
        except BaseException as error:
            state.update(status='FAIL', cleanup_failure_type=type(error).__name__)
            if emulator is not None and emulator.poll() is None:
                os.killpg(emulator.pid, signal.SIGKILL); emulator.wait()
                state['owned_emulator_stopped'] = True
        finally:
            if emulator_log is not None: emulator_log.close()
            if state['status'] == 'TEST_PASS_TEARDOWN_PENDING':
                state['status'] = (('PASS_SHARE_COMPONENTS_ONLY' if share else 'PASS_SOURCE_METADATA_QUERY_ONLY' if metadata else 'PASS_BINDER_SIMULATION_ONLY') if not state['package_cleanup_required']
                    and not state['awake_restore_required'] and state.get('owned_emulator_stopped') else 'FAIL')
            atomic_json(report, state)
            signal.signal(signal.SIGTERM, previous)
            print(state['status'], str(report.relative_to(ROOT)), flush=True)
        if state['status'] not in ('PASS_BINDER_SIMULATION_ONLY', 'PASS_SOURCE_METADATA_QUERY_ONLY', 'PASS_SHARE_COMPONENTS_ONLY') and sys.exc_info()[0] is None:
            raise RuntimeError('Owned Binder probe teardown incomplete')


if __name__ == '__main__':
    main()
