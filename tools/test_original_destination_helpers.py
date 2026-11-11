"""Host-only evidence/admission regressions. Never invokes adb or credentials."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))


def module(name):
    spec = importlib.util.spec_from_file_location(name, TOOLS / (name + '.py'))
    value = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(value)
    return value


class Reports(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='docsafe-report-proof-')
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.attempts = self.root / '.local/verification/original-destination-attempts'
        self.attempts.mkdir(parents=True)
        self.probe = module('probe_emulator_original_destination')
        self.probe.ROOT = self.root
        self.probe.ready = lambda: None
        self.probe.fixtures = lambda: set()
        self.device = mock.Mock(side_effect=RuntimeError('injected before device input'))
        self.probe.adb = self.device

    def write(self, **changes):
        state = dict(schema=1, status='FAIL', serial='emulator-5580', avd='docsafe-api35',
                     cleanup_required=True)
        state.update(changes)
        path = self.attempts / 'previous.json'
        path.write_text(json.dumps(state))
        return path

    def run_probe(self):
        with mock.patch.object(sys, 'argv', ['probe', 'save']), contextlib.redirect_stdout(io.StringIO()):
            self.probe.main()

    def test_uncertain_attempt_blocks_without_overwriting_evidence_or_device_input(self):
        path = self.write()
        original = path.read_bytes()
        with self.assertRaisesRegex(RuntimeError, 'uncertain'):
            self.run_probe()
        self.assertEqual(path.read_bytes(), original)
        self.assertEqual(len(list(self.attempts.glob('*.json'))), 1)
        self.device.assert_not_called()

    def test_unknown_state_and_truthy_reconciliation_do_not_admit_input(self):
        for changes in [dict(schema=2), dict(cleanup_required='false'),
                        dict(serial='physical-phone'), dict(operator_reconciled='true')]:
            with self.subTest(changes=changes):
                path = self.write(**changes)
                original = path.read_bytes()
                with self.assertRaises(RuntimeError):
                    self.run_probe()
                self.assertEqual(path.read_bytes(), original)
                self.device.assert_not_called()

    def test_distinct_attempts_preserve_prior_pass_and_fail_history(self):
        previous = self.write(status='PASS', cleanup_required=False)
        before = previous.read_bytes()
        with self.assertRaisesRegex(RuntimeError, 'injected'):
            self.run_probe()
        first = next(p for p in self.attempts.glob('*.json') if p != previous)
        failed = json.loads(first.read_text())
        self.assertEqual(failed['status'], 'FAIL')
        self.assertTrue(failed['cleanup_required'])
        failed['operator_reconciled'] = True
        first.write_text(json.dumps(failed))
        first_before = first.read_bytes()
        with self.assertRaisesRegex(RuntimeError, 'injected'):
            self.run_probe()
        self.assertEqual(previous.read_bytes(), before)
        self.assertEqual(first.read_bytes(), first_before)
        self.assertEqual(len(list(self.attempts.glob('*.json'))), 3)


class CredentialGuard(unittest.TestCase):
    def test_foreign_device_refuses_before_reading_any_credential(self):
        unlock = module('unlock_owned_emulator_fixture')
        with mock.patch.object(unlock, 'guard', side_effect=RuntimeError('foreign device')), \
                mock.patch.object(unlock.os, 'open') as opening, mock.patch.object(unlock, 'adb') as device:
            with self.assertRaisesRegex(RuntimeError, 'foreign'):
                unlock.main()
            opening.assert_not_called()
            device.assert_not_called()

    def test_secret_command_timeout_has_sanitized_error_and_suppressed_context(self):
        unlock = module('unlock_owned_emulator_fixture')
        secret = 'public-test-secret'
        with mock.patch.object(unlock.subprocess, 'run', side_effect=subprocess.TimeoutExpired([secret], 1)):
            with self.assertRaises(RuntimeError) as error:
                unlock.private_call('shell', 'input', 'text', secret)
        self.assertNotIn(secret, str(error.exception))
        self.assertTrue(error.exception.__suppress_context__)


if __name__ == '__main__':
    unittest.main()
