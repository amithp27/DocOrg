#!/usr/bin/env python3
"""Disposable fixtures only: no SDK, emulator or actual application calls."""
from pathlib import Path
import hashlib
import json
import tempfile
import unittest
from unittest.mock import patch
import probe_index_worker_owned_emulator as probe


class ProbeGuards(unittest.TestCase):
    def load(self, fault=None):
        with tempfile.TemporaryDirectory(prefix='docsafe-binder-input-') as name:
            root = Path(name).resolve()
            folder = root / '.local/verification/build'; folder.mkdir(parents=True)
            files = probe.probe_sources(root)
            sources = {}
            for filename, path in files.items():
                path.parent.mkdir(parents=True, exist_ok=True); path.write_text('public fixture ' + filename)
                sources[filename] = hashlib.sha256(path.read_bytes()).hexdigest()
            apk = folder / 'probe.apk'; apk.write_bytes(b'public APK fixture')
            digest = hashlib.sha256(apk.read_bytes()).hexdigest()
            value = {'status': 'BUILT_NOT_RUNTIME_ADMITTED', 'package': probe.PACKAGE,
                     'apk': str(apk.relative_to(root)), 'apk_sha256': digest, 'sources': sources}
            if fault == 'status': value['status'] = 'PENDING'
            elif fault == 'package': value['package'] = 'not.our.probe'
            elif fault == 'hash': apk.write_bytes(b'changed fixture')
            elif fault == 'source': files['Wire.java'].write_text('changed source')
            report = folder / 'build.json'; report.write_text(json.dumps(value))
            with patch.object(probe, 'ROOT', root), patch.object(probe, 'APK_SHA', digest), \
                    patch.object(probe.subprocess, 'Popen') as spawn, \
                    patch.object(probe, 'run_leased_process') as command:
                if fault:
                    with self.assertRaises(RuntimeError): probe.load_build(report)
                else: self.assertEqual(probe.load_build(report), apk)
                spawn.assert_not_called(); command.assert_not_called()

    def test_exact_public_build_is_accepted_without_device_access(self): self.load()
    def test_pending_build_refuses(self): self.load('status')
    def test_other_package_refuses(self): self.load('package')
    def test_changed_apk_refuses(self): self.load('hash')
    def test_changed_source_refuses(self): self.load('source')

    def result(self):
        return {'run_nonce': 'a' * 32, 'status': 'PASS_BINDER_SIMULATION', 'groups': 3,
                'assertions': 56, 'cleanup_pending': False, 'pending_bindings': 0,
                'actual_sqlite_jni_keys': 'NOT_RUN', 'deadline_expired': False,
                'phase': 'complete', 'ownership_model': 'application-owned',
                'production_ui_lifecycle': 'NOT_RUN'}

    def test_complete_scoped_result_is_accepted(self):
        probe.validate_result(self.result(), 'a' * 32)

    def test_metadata_scope_is_separate_and_never_admits_real_intake(self):
        value = self.result(); value.update(status='PASS_SOURCE_METADATA_QUERY', groups=4, pending_queries=0, real_intake_admitted=False)
        probe.validate_result(value, 'a' * 32, True)
        with self.assertRaises(RuntimeError): probe.validate_result(value, 'a' * 32)
        value['real_intake_admitted'] = True
        with self.assertRaises(RuntimeError): probe.validate_result(value, 'a' * 32, True)

    def test_share_scope_is_separate_and_cannot_admit_grants_or_application(self):
        value = self.result()
        value.update(status='PASS_SHARE_COMPONENTS', groups=5, pending_proxies=0,
                     real_share_admitted=False, actual_provider_and_uri_grants='NOT_RUN',
                     private_control_codec='PASS', private_control_cross_uid='NOT_RUN')
        probe.validate_result(value, 'a' * 32, share=True)
        with self.assertRaises(RuntimeError): probe.validate_result(value, 'a' * 32)
        with self.assertRaises(RuntimeError): probe.validate_result(value, 'a' * 32, metadata=True, share=True)
        for key, wrong in [('real_share_admitted', True), ('actual_provider_and_uri_grants', 'PASS'),
                           ('private_control_codec', 'NOT_RUN'), ('private_control_cross_uid', 'PASS'),
                           ('pending_proxies', 1), ('pending_proxies', False)]:
            changed = dict(value); changed[key] = wrong
            with self.subTest(key=key), self.assertRaises(RuntimeError):
                probe.validate_result(changed, 'a' * 32, share=True)

    def test_stale_failed_partial_or_pending_results_refuse(self):
        for key, wrong in [('run_nonce', 'b' * 32), ('status', 'RUNNING'), ('groups', True),
                           ('groups', 2), ('assertions', True), ('assertions', 49),
                           ('cleanup_pending', 0), ('cleanup_pending', True),
                           ('pending_bindings', False), ('pending_bindings', 1),
                           ('actual_sqlite_jni_keys', 'PASS'), ('deadline_expired', True),
                           ('deadline_expired', 0), ('phase', 'normal'),
                           ('ownership_model', 'activity-owned'), ('production_ui_lifecycle', 'PASS')]:
            value = self.result(); value[key] = wrong
            with self.subTest(key=key, wrong=wrong), self.assertRaisesRegex(RuntimeError, 'stale, incomplete or failed'):
                probe.validate_result(value, 'a' * 32)

    def test_package_absence_requires_successful_exact_listing(self):
        self.assertFalse(probe.package_present(0, ''))
        self.assertTrue(probe.package_present(0, 'package:' + probe.PACKAGE))
        for code in [1, 2, 126, 127]:
            with self.assertRaisesRegex(RuntimeError, 'absence is unknown'):
                probe.package_present(code, '')
        with self.assertRaisesRegex(RuntimeError, 'Unexpected filtered'):
            probe.package_present(0, 'package:another.package')

    def test_process_absence_requires_successful_complete_listing(self):
        self.assertEqual(probe.probe_processes(0, 'NAME\ninit\nadbd\n'), [])
        self.assertEqual(probe.probe_processes(0, 'NAME\ninit\n' + probe.PACKAGE + '\n'), [probe.PACKAGE])
        for code in [1, 2, 126, 127]:
            with self.assertRaisesRegex(RuntimeError, 'absence is unknown'):
                probe.probe_processes(code, '')
        for output in ['', 'NAME', 'NAME\nadbd', 'WRONG\ninit']:
            with self.assertRaises(RuntimeError): probe.probe_processes(0, output)

    def test_uid_requires_successful_exact_nonisolated_user_zero_row(self):
        self.assertEqual(probe.package_uid(0, 'package:' + probe.PACKAGE + ' uid:10123'), 10123)
        for code, row in [(1, 'package:' + probe.PACKAGE + ' uid:10123'), (0, ''),
                          (0, 'package:other.package uid:10123'),
                          (0, 'package:' + probe.PACKAGE + ' uid:9999'),
                          (0, 'package:' + probe.PACKAGE + ' uid:20000')]:
            with self.assertRaises(RuntimeError): probe.package_uid(code, row)

    def test_log_transport_refuses_errors_duplicates_and_stale_nonce(self):
        value = self.result(); encoded = json.dumps(value)
        self.assertEqual(probe.logged_result(0, '--------- beginning of main\n' + encoded, 'a' * 32), value)
        self.assertIsNone(probe.logged_result(0, encoded, 'b' * 32))
        with self.assertRaises(RuntimeError): probe.logged_result(1, '', 'a' * 32)
        with self.assertRaisesRegex(RuntimeError, 'Duplicate'):
            probe.logged_result(0, encoded + '\n' + encoded, 'a' * 32)


if __name__ == '__main__': unittest.main()
