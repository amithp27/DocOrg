#!/usr/bin/env python3
"""Run only the generated Java-codec/bridge/Binder index probe on DocSafe's owned API35 AVD.

Full fresh emulator lifetime holds the shared lease. No credential/CE unlock, main-app data,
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
from probe_sqlcipher_owned_emulator import atomic_json, ROOT, SERIAL, AVD as TEMPLATE_AVD, SDK, ADB
from build_index_bridge_runtime_probe import probe_sources, load_native, PACKAGE_PREFIX
PACKAGE = None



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
        if isinstance(value, dict) and value.get('run_nonce') == nonce and 'status' in value:
            matches.append(value)
    if len(matches) > 1:
        raise RuntimeError('Duplicate generated result; refuse ambiguity')
    return matches[0] if matches else None


def load_build(path):
    allowed = (ROOT / '.local/verification').resolve()
    if path.is_symlink() or allowed not in path.resolve().parents or path.stat().st_size > 262144:
        raise RuntimeError('Probe build report scope/bounds')
    built = json.loads(path.read_text())
    if built.get('status') != 'BUILT_NOT_RUNTIME_ADMITTED' or re.fullmatch(re.escape(PACKAGE_PREFIX)+r'[0-9a-f]{32}',str(built.get('package'))) is None or built.get('inputs_unchanged') is not True:
        raise RuntimeError('Expected generated runtime build')
    global PACKAGE
    if PACKAGE is not None and PACKAGE != built['package']: raise RuntimeError('Probe package changed')
    PACKAGE = built['package']
    apk = ROOT / built['apk']
    if (allowed not in apk.resolve().parents or apk.is_symlink() or apk.name != 'probe.apk' or
            not 0 < apk.stat().st_size <= 40000000 or sha(apk) != built.get('apk_sha256') or apk.stat().st_size != built.get('apk_bytes')):
        raise RuntimeError('Probe APK scope/pin mismatch')
    files = probe_sources(ROOT)
    if built.get('sources') != {name:sha(p) for name,p in files.items()}:
        raise RuntimeError('Probe source differs from build')
    if not built.get('tool_inputs') or any(sha(ROOT/name) != digest for name,digest in built['tool_inputs'].items()):
        raise RuntimeError('Build tool input changed')
    if load_native(ROOT / built['native']['report'])[1] != built['native']:
        raise RuntimeError('Native report/artifact/source identity changed')
    codec = path.parent/'flutter-codec.jar'
    if codec.is_symlink() or sha(codec) != built.get('codec',{}).get('jar_sha256'):
        raise RuntimeError('Codec artifact changed')
    classes = built.get('codec',{}).get('classes',{})
    if not 0 < len(classes) <= 128 or not 0 < built['codec'].get('uncompressed_bytes',0) <= 2097152:
        raise RuntimeError('Codec closure bounds')
    return apk


def validate_result(value, nonce):
    required = {'documents':10000,'members':1,'trips':1,'initial_rows_verified':10000,
        'reopened_rows_verified':10000,'initial_pages':200,'reopened_pages':200,
        'joined_closes':3,'key_transfers_wiped':8,'batch_count':80,'fresh_bridge_cycles':3,
        'claims':6,'rejected_calls':6}
    true_fields = ['claim_only_no_worker','consumed_refused','unclaimed_refused',
        'older_issued_refused','stale_close_preserved_fresh_worker','wrong_cookie_no_rows',
        'active_generation_revoked','claim_generation_changed_refused',
        'claim_authorization_revoked_refused','final_owner_joined']
    if (value.get('run_nonce') != nonce or value.get('status') != 'PASS_INDEX_BRIDGE_RUNTIME_COMPONENT_ONLY'
        or value.get('phase') != 'complete' or any(type(value.get(k)) is not int or value[k] != v for k,v in required.items())
        or any(value.get(k) is not True for k in true_fields)
        or not 0 < value.get('max_batch_bytes',0) <= 524288
        or value.get('authorization') != 'SYNTHETIC_GENERATION_ONLY'
        or any(value.get(k) != 'NOT_RUN' for k in ['root_auth','dart_engine','app_ui','physical_device'])
        or value.get('cleanup_unknown') is True):
        raise RuntimeError('Generated bridge runtime result failed/incomplete')


def main():
    lease = inherited_lease_fd()
    if len(sys.argv) != 2: raise SystemExit('Pass generated real-runtime APK build report')
    built = Path(sys.argv[1]).resolve(strict=True)
    apk = load_build(built)
    build_sha = sha(built)
    APK_SHA = sha(apk)
    # Fresh generated config only; never read/copy an existing AVD or data image.
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    host = ROOT / '.local/verification' / (f'index-bridge-runtime-emulator-{stamp}-{os.getpid()}')
    host.mkdir(mode=0o700)
    avd = 'docsafe-index-bridge-' + uuid.uuid4().hex
    avd_home = host/'avd'; avd_home.mkdir(mode=0o700)
    avd_data = avd_home/(avd+'.avd'); avd_data.mkdir(mode=0o700)
    config = {'abi.type':'arm64-v8a','hw.cpu.arch':'arm64', 'hw.lcd.density':'420',
        'hw.lcd.height':'1920','hw.lcd.width':'1080',
        'image.sysdir.1':'system-images/android-35/default/arm64-v8a/',
        'tag.id':'default','target':'android-35'}
    config.update({'avd.id':avd,'avd.name':avd,'avd.ini.encoding':'UTF-8',
        'disk.dataPartition.size':'2G','hw.ramSize':'1536','hw.cpu.ncore':'2',
        'hw.gpu.enabled':'yes','hw.gpu.mode':'swiftshader_indirect',
        'hw.keyboard':'yes','hw.sdCard':'no','hw.audioInput':'no','hw.audioOutput':'no',
        'fastboot.forceColdBoot':'yes','fastboot.forceFastBoot':'no',
        'firstboot.bootFromDownloadableSnapshot':'no','firstboot.bootFromLocalSnapshot':'no',
        'firstboot.saveToLocalSnapshot':'no','showDeviceFrame':'no'})
    avd_config = avd_data / 'config.ini'
    avd_config.write_text(''.join(k+'='+v+'\n' for k,v in config.items()))
    (avd_home / (avd+'.ini')).write_text('avd.ini.encoding=UTF-8\npath='+str(avd_data)+'\ntarget=android-35\n')
    requested_config = host / 'requested-config.ini'
    requested_config.write_bytes(avd_config.read_bytes())
    config_sha = sha(requested_config)
    report = host / 'report.json'
    nonce = uuid.uuid4().hex
    state = {'status':'PENDING','scope':'Actual Java codec/bridge/Binder/native; synthetic authorization only',
             'serial':SERIAL,'avd':avd,'fresh_avd':True,'package':PACKAGE,'runtime_deadline_seconds':240,'build_report':str(built.relative_to(ROOT)),'build_report_sha256':build_sha,
             'avd_config_sha256':config_sha,'apk_sha256':APK_SHA,'run_nonce':nonce,'steps':[],
             'package_cleanup_required':False,'owned_emulator_stopped':False,'cleanup_unknown':False}
    atomic_json(report,state)
    env = {'PATH': '/usr/bin:/bin:/usr/sbin:/sbin', 'LANG': 'C', 'LC_ALL': 'C',
           'ANDROID_AVD_HOME': str(avd_home),
           'ANDROID_USER_HOME': str(ROOT / '.local/android-user'),
           'ANDROID_EMULATOR_HOME': str(ROOT / '.local/android-user'),
           'ANDROID_HOME': str(SDK), 'ANDROID_SDK_ROOT': str(SDK),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    if 'HOME' in os.environ:
        env['HOME'] = os.environ['HOME']
    import platform
    state['host_environment'] = {'platform':platform.platform(),'python':platform.python_version()}
    runtime_tools = [ADB,SDK/'emulator/emulator']
    state['runtime_tools'] = {str(p):sha(p) for p in runtime_tools}
    emulator = emulator_log = None
    validated = False
    sequence = 0
    operation_deadline = None
    runtime_deadline = None

    def adb(*args, allow_failure=False, timeout=20):
        nonlocal sequence
        sequence += 1
        if operation_deadline is not None:
            remaining = operation_deadline-time.monotonic()
            if remaining <= 0: raise RuntimeError('Operation deadline')
            timeout = min(timeout,remaining)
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
        if (adb('emu', 'avd', 'name')[1].splitlines() != [avd, 'OK'] or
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
        observed_uid = package_uid(*owned_result('pm','list','packages','-U','--user','0',PACKAGE,allow_failure=True))
        if 'probe_uid' in state and observed_uid != state['probe_uid']:
            raise RuntimeError('Installed UID changed; preserve package')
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
        # One generated APK/package per attempt, including failed/uncertain runs.
        # Never overwrite/remove an existing attempt marker to obtain a retry.
        with (built.parent/'runtime-attempt.json').open('x') as attempt:
            json.dump({'run_nonce':nonce,'package':PACKAGE,'report':str(report.relative_to(ROOT))},attempt)
            attempt.flush(); os.fsync(attempt.fileno())
        code, missing = adb('get-state', allow_failure=True)
        if code == 0 or 'not found' not in missing:
            raise RuntimeError('Reserved serial already exists or is uncertain')
        emulator_log = (host / 'emulator.log').open('x')
        emulator = subprocess.Popen([str(SDK / 'emulator/emulator'), '-avd', avd, '-port', '5580',
            '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot-load', '-no-snapshot-save', '-memory', '1536',
            '-cores', '2', '-gpu', 'swiftshader_indirect'], env=env, cwd=ROOT,
            stdin=subprocess.DEVNULL, stdout=emulator_log, stderr=subprocess.STDOUT,
            start_new_session=True, pass_fds=(lease,))
        runtime_deadline = time.monotonic()+240
        deadline = min(runtime_deadline,time.monotonic()+120)
        operation_deadline = runtime_deadline
        while True:
            if emulator.poll() is not None:
                raise RuntimeError('Owned emulator exited during boot')
            code, text = adb('shell', 'getprop sys.boot_completed', allow_failure=True, timeout=10)
            if code == 0 and text == '1':
                break
            if time.monotonic() >= deadline:
                raise RuntimeError('Owned emulator boot deadline')
            time.sleep(1)
        operation_deadline = runtime_deadline
        identity(); validated = True
        # A fresh credential-free image should unlock itself during boot. Do not
        # send unlock gestures, credentials, locksettings or reset commands.
        if owned('am','get-started-user-state','0') != 'RUNNING_UNLOCKED':
            owned_result('dumpsys','user',allow_failure=True)
            raise RuntimeError('Fresh generated AVD user remains locked; no unlock attempted')
        state['device_os'] = {'sdk':owned('getprop','ro.build.version.sdk'),'fingerprint':owned('getprop','ro.build.fingerprint'),'abi':owned('getprop','ro.product.cpu.abi')}
        if package_present(*owned_result('pm', 'list', 'packages', '-u', '--user', '0', PACKAGE, allow_failure=True)):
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
        owned_result('cmd','package','resolve-activity','--brief','--user','0','-n',
            PACKAGE+'/dev.docorg.docorg.IndexBridgeRuntimeProbeActivity',allow_failure=True)
        owned('am','start','--user','0','-W','-n',PACKAGE+'/dev.docorg.docorg.IndexBridgeRuntimeProbeActivity',
              '--es','run_nonce',nonce)
        print('Owned AVD: actual Java codec/bridge/Binder runtime',flush=True)
        deadline = runtime_deadline
        operation_deadline = deadline
        phase_deadline = time.monotonic()+45
        phase = None
        while True:
            identity()
            code,text = adb('shell',shlex.join(['logcat','-d','-T',since,'-b','main','-v','raw',
                '--uid='+str(uid),'-s','DocSafeIndexBridgeResult:I','DocSafeIndexBridgeProgress:I','*:S']),allow_failure=True)
            value = logged_result(code,text,nonce)
            progress = [json.loads(line) for line in text.splitlines() if line.startswith('{')]
            phases = [v['phase'] for v in progress if v.get('run_nonce') == nonce and 'status' not in v and 'phase' in v]
            if phases and phases[-1] != phase:
                phase = phases[-1]; phase_deadline = time.monotonic()+45
                state['last_phase'] = phase; atomic_json(report,state)
                print('phase',phase,flush=True)
            if value is not None:
                atomic_json(host/'public-result.json',value); state['result'] = value
                validate_result(value,nonce); break
            if time.monotonic() >= deadline or time.monotonic() >= phase_deadline:
                raise RuntimeError('Generated runtime/phase deadline')
            time.sleep(1)
        if sha(built) != build_sha or sha(requested_config) != config_sha or load_build(built) != apk:
            raise RuntimeError('Probe build changed during runtime')
        targets = probe_processes(*owned_result('ps', '-A', '-o', 'NAME', allow_failure=True))
        if PACKAGE not in targets:
            raise RuntimeError('Process listing positive control failed')
        state['observed_probe_processes'] = targets
        state['status'] = 'TEST_PASS_TEARDOWN_PENDING'
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__, failure=str(error)[:256])
        raise
    finally:
        operation_deadline = time.monotonic()+60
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
                identity(); adb('emu', 'kill')
            if emulator is not None:
                try: emulator.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    emulator.terminate()
                    try: emulator.wait(timeout=5)
                    except subprocess.TimeoutExpired: emulator.kill(); emulator.wait(timeout=5)
                # ADB may briefly retain an offline transport after the actual
                # owned Popen has joined. Require observed serial absence rather
                # than treating a transient offline result as either success or
                # a permanently unknown teardown. Never affect another device.
                transport_absent = False
                for attempt in range(15):
                    observed = subprocess.run([str(ADB), 'devices', '-l'],
                        text=True, capture_output=True, timeout=5)
                    rows = observed.stdout.splitlines()
                    valid = observed.returncode == 0 and rows and rows[0].strip() == 'List of devices attached'
                    if valid and not any(row.split() and row.split()[0] == SERIAL for row in rows[1:]):
                        transport_absent = True
                        state['transport_absence_observation'] = observed.stdout
                        break
                    time.sleep(0.5)
                if not transport_absent:
                    raise RuntimeError('Owned emulator process ended but transport absence unknown')
                state['owned_emulator_stopped'] = True
        except BaseException as error:
            state.update(status='FAIL',cleanup_failure_type=type(error).__name__,cleanup_failure=str(error)[:256],cleanup_unknown=True)
            if emulator is not None and emulator.poll() is None:
                emulator.terminate()
                try: emulator.wait(timeout=5)
                except subprocess.TimeoutExpired: emulator.kill(); emulator.wait(timeout=5)
                state['owned_emulator_stopped'] = False
        finally:
            if emulator_log is not None: emulator_log.close()
            try:
                state['emulator_written_config_sha256'] = sha(avd_config)
                state['inputs_unchanged'] = (sha(built) == build_sha and sha(requested_config) == config_sha and load_build(built) == apk
                    and state['runtime_tools'] == {str(p):sha(p) for p in runtime_tools})
            except BaseException:
                state['inputs_unchanged'] = False
            if state['status'] == 'TEST_PASS_TEARDOWN_PENDING':
                state['status'] = ('PASS_INDEX_BRIDGE_RUNTIME_COMPONENT_ONLY' if not state['package_cleanup_required']
                    and not state['cleanup_unknown'] and state.get('owned_emulator_stopped') and state['inputs_unchanged'] else 'FAIL')
            atomic_json(report, state)
            signal.signal(signal.SIGTERM, previous)
            print(state['status'], str(report.relative_to(ROOT)), flush=True)
        if state['status'] != 'PASS_INDEX_BRIDGE_RUNTIME_COMPONENT_ONLY' and sys.exc_info()[0] is None:
            raise RuntimeError('Owned Binder probe teardown incomplete')


if __name__ == '__main__':
    main()
