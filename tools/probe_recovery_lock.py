#!/usr/bin/env python3
"""Host-only synthetic recovery lock experiment; not product storage.

Uses one temporary root and cooperating SQLite writers. It does not prove
Android behavior, power-loss durability, path safety or arbitrary concurrency.
"""
import os
from pathlib import Path
import select
import sqlite3
import subprocess
import sys
import tempfile


def connect(root, timeout):
    db = sqlite3.connect(root / 'index.sqlite', timeout=timeout)
    db.execute('PRAGMA journal_mode=WAL')
    db.execute('PRAGMA synchronous=FULL')
    return db


def writer(root):
    db = connect(root, 2)
    db.execute('BEGIN IMMEDIATE')
    with (root / 'pending.partial').open('xb') as output:
        output.write(b'synthetic uncommitted ciphertext placeholder')
        output.flush()
        os.fsync(output.fileno())
    print('READY', flush=True)
    sys.stdin.readline()  # Parent terminates the process while the lock is held.
    db.rollback()
    db.close()


def recover(root, timeout):
    db = connect(root, timeout)
    try:
        db.execute('BEGIN IMMEDIATE')
        referenced = {row[0] for row in db.execute('SELECT name FROM objects')}
        candidate = root / 'pending.partial'  # Only this fixture, never a scan.
        if candidate.name not in referenced and candidate.exists():
            candidate.unlink()
        db.commit()
    finally:
        db.close()


def main():
    if len(sys.argv) == 3 and sys.argv[1] == '--worker':
        writer(Path(sys.argv[2]))
        return
    with tempfile.TemporaryDirectory(prefix='docsafe-recovery-lock-') as temp:
        root = Path(temp)
        (root / 'committed.enc').write_bytes(b'synthetic committed ciphertext')
        db = connect(root, 2)
        db.execute('CREATE TABLE objects (name TEXT NOT NULL)')
        db.execute('INSERT INTO objects VALUES (?)', ('committed.enc',))
        db.commit()
        db.close()
        proc = subprocess.Popen(
            [sys.executable, __file__, '--worker', str(root)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
        )
        try:
            readable, _, _ = select.select([proc.stdout], [], [], 10)
            if not readable or proc.stdout.readline().strip() != 'READY':
                raise RuntimeError('writer did not reach the barrier')
            try:
                recover(root, 0.2)
            except sqlite3.OperationalError as error:
                if 'locked' not in str(error).lower():
                    raise
            else:
                raise RuntimeError('recovery did not respect active writer')
            if not (root / 'pending.partial').exists():
                raise RuntimeError('active writer data was removed')
            proc.kill()
            proc.wait(timeout=5)
            recover(root, 2)
            if (root / 'pending.partial').exists():
                raise RuntimeError('orphan remained after recovery')
            if (root / 'committed.enc').read_bytes() != b'synthetic committed ciphertext':
                raise RuntimeError('committed data changed')
            (root / 'pending.partial').write_bytes(b'synthetic referenced fixture')
            db = connect(root, 2)
            db.execute('INSERT INTO objects VALUES (?)', ('pending.partial',))
            db.commit()
            db.close()
            recover(root, 2)
            if (root / 'pending.partial').read_bytes() != b'synthetic referenced fixture':
                raise RuntimeError('referenced fixture was removed')
            print('PASS: active writer blocks recovery; orphan removed; referenced data preserved')
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
            proc.stdin.close()
            proc.stdout.close()


if __name__ == '__main__':
    main()
