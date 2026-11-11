#!/usr/bin/env python3
"""No SDK/device calls: refuse bad provenance or pending recovery before spawn."""
from pathlib import Path
from contextlib import redirect_stdout
import io
import json
import shlex
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import probe_sqlcipher_owned_emulator as probe


class EmulatorGuardTest(unittest.TestCase):
    def blocked(self, *, status='BUILT_NOT_RUNTIME_ADMITTED', foreign=False,
                wrong_hash=False, restore=False, previous='1'):
        with tempfile.TemporaryDirectory(prefix='docsafe-emulator-guard-') as name:
            root = Path(name).resolve()
            cache = root / '.toolchains/sqlcipher-android-reference/fixture'
            cache.mkdir(parents=True)
            (cache / 'proof').write_bytes(b'public fixture')
            (cache / 'libsqlcipher.so').write_bytes(b'public fixture')
            verification = root / '.local/verification'
            verification.mkdir(parents=True)
            report = verification / 'build.json'
            report.write_text(json.dumps({
                'status': status,
                'binary': '/outside-owned-cache/proof' if foreign else
                          '.toolchains/sqlcipher-android-reference/fixture/proof',
                'library': '.toolchains/sqlcipher-android-reference/fixture/libsqlcipher.so',
            }))
            awake = verification / 'docsafe-emulator-awake.json'
            awake.write_text(json.dumps({'serial': probe.SERIAL, 'avd': probe.AVD,
                                         'restore_required': restore, 'previous': previous}))
            def digest(path):
                if wrong_hash:
                    return 'not-pinned'
                return probe.LIBRARY_SHA if path.name == 'libsqlcipher.so' else probe.BINARY_SHA
            captured = io.StringIO()
            with redirect_stdout(captured), patch.object(probe, 'ROOT', root), \
                    patch.object(probe, 'inherited_lease_fd', return_value=99), \
                    patch.object(probe, 'sha', side_effect=digest), \
                    patch.object(probe, 'run_leased_process') as run, \
                    patch.object(probe.subprocess, 'Popen') as spawn, \
                    patch('sys.argv', ['probe', str(report)]):
                expected = ('Expected standalone fixture build' if status != 'BUILT_NOT_RUNTIME_ADMITTED' else
                            'Reference path scope' if foreign else
                            'Reference artifact pin mismatch' if wrong_hash else
                            'Owned emulator awake baseline requires reconciliation')
                with self.assertRaisesRegex(RuntimeError, expected):
                    probe.main()
                run.assert_not_called()
                spawn.assert_not_called()
            self.assertFalse(list(verification.glob('sqlcipher-emulator-*')))

    def test_unverified_build_refuses_before_device_access(self):
        self.blocked(status='PENDING')

    def test_foreign_artifact_path_refuses_before_device_access(self):
        self.blocked(foreign=True)

    def test_wrong_artifact_hash_refuses_before_device_access(self):
        self.blocked(wrong_hash=True)

    def test_pending_or_nonboolean_restoration_refuses_before_device_access(self):
        self.blocked(restore=True)
        self.blocked(restore=0)

    def test_unknown_previous_awake_state_is_not_guessed(self):
        self.blocked(previous='unknown')

    def runtime_fault(self, mode):
        with tempfile.TemporaryDirectory(prefix='docsafe-emulator-fault-') as name:
            root = Path(name).resolve()
            cache = root / '.toolchains/sqlcipher-android-reference/fixture'
            cache.mkdir(parents=True)
            (cache / 'proof').write_bytes(b'public fixture')
            (cache / 'libsqlcipher.so').write_bytes(b'public fixture')
            verification = root / '.local/verification'
            verification.mkdir(parents=True)
            report = verification / 'build.json'
            report.write_text(json.dumps({'status': 'BUILT_NOT_RUNTIME_ADMITTED',
                'binary': '.toolchains/sqlcipher-android-reference/fixture/proof',
                'library': '.toolchains/sqlcipher-android-reference/fixture/libsqlcipher.so'}))
            awake = verification / 'docsafe-emulator-awake.json'
            awake.write_text(json.dumps({'serial': probe.SERIAL, 'avd': probe.AVD,
                                         'restore_required': False, 'previous': '1'}))
            class Emulator:
                pid = 999999999
                running = True
                joined = False
                def poll(self):
                    return None if self.running else 0
                def wait(self, timeout=None):
                    self.running = False
                    self.joined = True
                    return 0
            emulator = Emulator()
            restoring = False
            witnessed = False
            files, directories = {}, set()
            published_statuses = []
            real_atomic = probe.atomic_json
            def publish(path, value):
                if path.name == 'report.json':
                    published_statuses.append(value['status'])
                    if value['status'].startswith('PASS'):
                        self.assertTrue(emulator.joined, 'PASS was published before emulator join')
                real_atomic(path, value)
            def command(args, *, output, **kwargs):
                nonlocal restoring, witnessed
                parts = args[3:]
                text, code = '', 0
                if parts == ['get-state']:
                    text, code = 'error: device emulator-5580 not found', 1
                elif parts == ['emu', 'avd', 'name']:
                    text = probe.AVD + '\nOK'
                elif parts == ['emu', 'kill']:
                    emulator.running = False
                elif parts[0] == 'push':
                    files[parts[2]] = Path(parts[1]).read_bytes()
                elif parts[0] == 'pull':
                    Path(parts[2]).write_bytes(files[parts[1]])
                else:
                    self.assertEqual(parts[0], 'shell')
                    shell = shlex.split(parts[1])
                    if shell[0] == 'getprop':
                        text = {'sys.boot_completed': '1', 'ro.kernel.qemu': '1',
                                'ro.build.version.sdk': '35', 'ro.product.cpu.abi': 'arm64-v8a',
                                'ro.build.fingerprint': 'generated-fixture'}[shell[1]]
                    elif shell[:2] == ['settings', 'get']:
                        text = '1' if restoring else '15'
                    elif shell[:2] == ['settings', 'put']:
                        restoring = True
                    elif shell[0] == 'getconf':
                        text = '4096'
                    elif shell[0] == 'find':
                        if shell[1] == '/data/local/tmp':
                            text = '/data/local/tmp/docsafe-sqlcipher-native-existing' if mode == 'sync' else ''
                        else:
                            text = '\n'.join(sorted(set(files) | (directories - {shell[1]})))
                    elif shell[0] == 'mkdir':
                        current = next(verification.glob('sqlcipher-emulator-*/report.json'))
                        self.assertIs(json.loads(current.read_text())['cleanup_required'], True)
                        witnessed = True
                        if mode == 'mkdir':
                            raise subprocess.TimeoutExpired('public synthetic mkdir lost reply', 1)
                        directories.add(shell[-1])
                    elif shell[0] == 'chmod':
                        pass
                    elif shell[0] == 'sha256sum':
                        text = digest(Path(shell[1])) + '  ' + shell[1]
                    elif shell[0] == 'env':
                        healthy = bytes([17]) * 8192
                        altered = bytearray(healthy)
                        altered[128] ^= 1
                        files[shell[3] + '/healthy.db'] = healthy
                        files[shell[3] + '/altered.db'] = bytes(altered)
                        text = 'PASS_SQLCIPHER_ANDROID_REFERENCE groups=6'
                    elif shell[0] == 'stat':
                        path = shell[-1]
                        if path in directories:
                            text = 'directory:2000:700:4096'
                        else:
                            mode_bits = '700' if path.endswith('/android-arm64-proof') else '600'
                            text = 'regular file:2000:' + mode_bits + ':' + str(len(files[path]))
                    elif shell[0] == 'rm':
                        for path in shell[1:]:
                            del files[path]
                    elif shell[0] == 'rmdir':
                        path = shell[1]
                        self.assertFalse(any(name.startswith(path + '/') for name in files))
                        self.assertFalse(any(name.startswith(path + '/') for name in directories))
                        directories.remove(path)
                    elif shell[0] == 'sync':
                        if mode == 'sync':
                            self.assertTrue(restoring)
                            self.assertIs(json.loads(awake.read_text())['restore_required'], True)
                            witnessed = True
                            raise RuntimeError('public synthetic sync failure')
                    else:
                        self.fail('Unexpected fixture command')
                output.write(text)
                return code
            def digest(path):
                return probe.LIBRARY_SHA if path.name == 'libsqlcipher.so' else probe.BINARY_SHA
            captured = io.StringIO()
            with redirect_stdout(captured), patch.object(probe, 'ROOT', root), \
                    patch.object(probe, 'inherited_lease_fd', return_value=99), \
                    patch.object(probe, 'sha', side_effect=digest), \
                    patch.object(probe, 'run_leased_process', side_effect=command), \
                    patch.object(probe, 'atomic_json', side_effect=publish), \
                    patch.object(probe.subprocess, 'Popen', return_value=emulator), \
                    patch.object(probe.os, 'killpg') as kill, \
                    patch('sys.argv', ['probe', str(report)]):
                if mode == 'success':
                    probe.main()
                    self.assertTrue(witnessed)
                else:
                    with self.assertRaises((RuntimeError, subprocess.TimeoutExpired)) as observed_error:
                        probe.main()
                    self.assertTrue(witnessed, str(observed_error.exception))
                if mode == 'sync':
                    kill.assert_called_once_with(emulator.pid, probe.signal.SIGKILL)
                else:
                    kill.assert_not_called()
            self.assertIn('PASS_' if mode == 'success' else 'FAIL ', captured.getvalue())
            current = next(verification.glob('sqlcipher-emulator-*/report.json'))
            result = json.loads(current.read_text())
            self.assertEqual(result['status'], 'PASS_STANDALONE_NOT_ADMITTED' if mode == 'success' else 'FAIL')
            self.assertIs(result['cleanup_required'], mode == 'mkdir')
            self.assertIs(result['awake_restore_required'], mode == 'sync')
            self.assertIs(json.loads(awake.read_text())['restore_required'], mode == 'sync')
            if mode == 'success':
                self.assertTrue(emulator.joined)
                self.assertEqual(published_statuses[-2:], ['TEARDOWN_PENDING', 'PASS_STANDALONE_NOT_ADMITTED'])
                self.assertFalse(files)
                self.assertFalse(directories)

    def test_lost_mkdir_reply_retains_persisted_cleanup_ownership(self):
        self.runtime_fault('mkdir')

    def test_failed_restore_sync_does_not_clear_pending_flags(self):
        self.runtime_fault('sync')

    def test_pass_is_published_only_after_confirmed_emulator_join(self):
        self.runtime_fault('success')


if __name__ == '__main__':
    unittest.main()
