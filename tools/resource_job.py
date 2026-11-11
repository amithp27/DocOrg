#!/usr/bin/env python3
"""One heavy job across the shared workspace; refuse pressure/known busy tools.

Advisory lock, not an OS memory guarantee. No process killing, quota or daemon.
Usage: python3 tools/resource_job.py --check
       python3 tools/resource_job.py -- command [arguments...]
"""
from pathlib import Path
import fcntl
import os
import re
import subprocess
import sys
import stat

WORKSPACE = Path(__file__).resolve().parents[3]
LOCK = WORKSPACE / '.codex' / 'heavy-job.lock'
LEASE_FD_ENV = 'DOCSAFE_RESOURCE_LEASE_FD'
LEASE_VERSION_ENV = 'DOCSAFE_RESOURCE_LEASE_VERSION'


def inherited_lease_fd(expected_lock=LOCK):
    """Validate/retain an inherited advisory lease, never unlink its inode.

    Nested Python launchers must pass this exact FD to their heavy children.
    This is an accidental-concurrency guard, not authentication or a sandbox.
    """
    raw = os.environ.get(LEASE_FD_ENV, '')
    if os.environ.get(LEASE_VERSION_ENV) != '1' or not raw.isascii() or not raw.isdecimal():
        raise RuntimeError('Run this job through resource_job.py')
    fd = int(raw)
    if fd < 3:
        raise RuntimeError('Invalid inherited resource lease')
    actual, expected = os.fstat(fd), expected_lock.stat()
    if (not stat.S_ISREG(actual.st_mode) or
            (actual.st_dev, actual.st_ino) != (expected.st_dev, expected.st_ino)):
        raise RuntimeError('Resource lease inode mismatch')
    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    return fd


def blockers():
    snapshot = subprocess.run(['ps', '-axo', 'pid=,ppid=,comm=,args='],
                              capture_output=True, text=True, check=True)
    rows = []
    for line in snapshot.stdout.splitlines():
        fields = line.strip().split(None, 3)
        if len(fields) == 4:
            rows.append((int(fields[0]), int(fields[1]), fields[2], fields[3]))
    ancestors, current = {os.getpid()}, os.getppid()
    parents = {pid: parent for pid, parent, _, _ in rows}
    while current and current not in ancestors:
        ancestors.add(current)
        current = parents.get(current, 0)
    busy = []
    for pid, _, command, args in rows:
        if pid in ancestors:
            continue
        name, lower = Path(command).name.lower(), args.lower()
        project = 'tripmate' if 'tripmate' in lower else 'DocSafe' if 'project_docwallet' in lower else 'other'
        tool = name in {'dart', 'dartvm', 'dartaotruntime', 'flutter_tester', 'java', 'javac', 'gradle'}
        emulator = 'qemu-system' in name or name == 'emulator'
        compiler = name in {'clang', 'clang++', 'cc1', 'swift-frontend', 'ld', 'ld64'}
        browser_test = 'chrome' in lower and '--user-data-dir=' in lower and 'flutter_tools.' in lower
        if emulator or compiler or browser_test or (tool and project != 'other'):
            busy.append(f'{project}: {name} (pid {pid})')
    return busy


def main():
    args = sys.argv[1:]
    check = args == ['--check']
    if not check and (len(args) < 2 or args[0] != '--'):
        raise SystemExit('Use --check or -- command [arguments...]')
    LOCK.parent.mkdir(parents=True, exist_ok=True)
    with LOCK.open('a+') as owner:
        try:
            fcntl.flock(owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit('Deferred: another workspace heavy job holds the resource lock.')
        busy = blockers()
        pressure = subprocess.run(['memory_pressure', '-Q'], capture_output=True, text=True, check=True)
        free = re.search(r'memory free percentage:\s*(\d+)%', pressure.stdout)
        level = subprocess.run(['sysctl', '-n', 'kern.memorystatus_vm_pressure_level'],
                               capture_output=True, text=True)
        if free is None or level.returncode or not level.stdout.strip().isdigit():
            raise SystemExit('Deferred: memory-pressure status could not be verified.')
        if int(free.group(1)) < 30 or int(level.stdout.strip()) != 1:
            raise SystemExit('Deferred: memory pressure is not comfortably normal.')
        if busy:
            raise SystemExit('Deferred: existing heavy tools: ' + '; '.join(busy[:8]))
        if check:
            print('READY: lock available, normal memory pressure, no recognized heavy tools. Advisory check only.')
            return
        # Child inherits the lock as well, so a terminated wrapper cannot admit
        # another job while its direct child continues. Never unlink lock inode.
        child_env = os.environ.copy()
        child_env[LEASE_FD_ENV] = str(owner.fileno())
        child_env[LEASE_VERSION_ENV] = '1'
        result = subprocess.run(args[1:], pass_fds=(owner.fileno(),), env=child_env)
        raise SystemExit(result.returncode)


if __name__ == '__main__':
    main()
