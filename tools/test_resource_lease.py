#!/usr/bin/env python3
"""Disposable-process lease tests; no real SDK, emulator or shared lock used."""
from pathlib import Path
import fcntl
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV

TOOLS = Path(__file__).resolve().parent
CHILD = """from pathlib import Path
import os,sys,time
Path(sys.argv[1]).write_text(str(os.getpid()))
time.sleep(60)
"""
PARENT = """from pathlib import Path
import os,signal,subprocess,sys
sys.path.insert(0,sys.argv[1])
from resource_job import inherited_lease_fd
from probe_sqlcipher_commoncrypto import run_leased_process,terminated
lease=inherited_lease_fd(Path(sys.argv[2]))
signal.signal(signal.SIGTERM,terminated)
try:
 run_leased_process([sys.executable,'-B','-c',sys.argv[4],sys.argv[3]],
  cwd=Path(sys.argv[2]).parent,env=os.environ.copy(),output=subprocess.DEVNULL,
  lease=lease,timeout=float(sys.argv[5]))
except (InterruptedError,subprocess.TimeoutExpired):
 pass
"""


class ResourceLeaseTest(unittest.TestCase):
    def test_missing_or_standard_stream_lease_refuses(self):
        for values in [{}, {LEASE_VERSION_ENV: '1', LEASE_FD_ENV: '1'}]:
            with patch.dict(os.environ, values, clear=True):
                with self.assertRaises(RuntimeError):
                    inherited_lease_fd()

    def test_exact_inode_required_and_existing_lease_is_retained(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            expected, foreign = root / 'lease', root / 'foreign'
            with expected.open('a+') as owner, foreign.open('a+') as other:
                fcntl.flock(owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
                with patch.dict(os.environ, {LEASE_VERSION_ENV: '1',
                                             LEASE_FD_ENV: str(owner.fileno())}):
                    self.assertEqual(inherited_lease_fd(expected), owner.fileno())
                with patch.dict(os.environ, {LEASE_VERSION_ENV: '1',
                                             LEASE_FD_ENV: str(other.fileno())}):
                    with self.assertRaises(RuntimeError):
                        inherited_lease_fd(expected)

    def exercise(self, mode):
        with tempfile.TemporaryDirectory(prefix='docsafe-lease-fixture-') as name:
            root = Path(name)
            lock, ready = root / 'lease', root / 'ready'
            parent = None
            child_pid = None
            child_signalled = False
            try:
                with lock.open('a+') as owner:
                    fcntl.flock(owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    env = os.environ.copy()
                    env.update({LEASE_VERSION_ENV: '1', LEASE_FD_ENV: str(owner.fileno())})
                    parent = subprocess.Popen(
                        [sys.executable, '-B', '-c', PARENT, str(TOOLS), str(lock),
                         str(ready), CHILD, '0.5' if mode == 'timeout' else '10'],
                        env=env, pass_fds=(owner.fileno(),),
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                        start_new_session=True,
                    )
                deadline = time.monotonic() + 3
                while not ready.is_file() and time.monotonic() < deadline:
                    time.sleep(0.01)
                self.assertTrue(ready.is_file(), 'Owned fixture child did not start')
                child_pid = int(ready.read_text())
                self.assertGreater(child_pid, 1)
                self.assertEqual(os.getpgid(child_pid), child_pid)
                if mode == 'kill':
                    parent.kill()
                    parent.wait(timeout=3)
                    with lock.open('a+') as candidate:
                        with self.assertRaises(BlockingIOError):
                            fcntl.flock(candidate, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    os.killpg(child_pid, signal.SIGKILL)
                    child_signalled = True
                elif mode == 'term':
                    parent.terminate()
                    self.assertEqual(parent.wait(timeout=3), 0)
                    child_signalled = True  # Handler killed and joined it.
                else:
                    self.assertEqual(parent.wait(timeout=3), 0)
                    child_signalled = True
                deadline = time.monotonic() + 3
                with lock.open('a+') as candidate:
                    while True:
                        try:
                            fcntl.flock(candidate, fcntl.LOCK_EX | fcntl.LOCK_NB)
                            break
                        except BlockingIOError:
                            if time.monotonic() >= deadline:
                                self.fail('Owned fixture retained the lease after exit')
                            time.sleep(0.01)
            finally:
                if parent is not None and parent.poll() is None:
                    parent.kill()
                    parent.wait(timeout=3)
                if child_pid is not None and not child_signalled:
                    try:
                        os.killpg(child_pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass

    def test_child_retains_lease_after_parent_sigkill(self):
        self.exercise('kill')

    def test_sigterm_handler_kills_and_joins_owned_child(self):
        self.exercise('term')

    def test_timeout_kills_and_joins_owned_child(self):
        self.exercise('timeout')


if __name__ == '__main__':
    unittest.main()
