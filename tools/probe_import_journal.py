#!/usr/bin/env python3
"""Synthetic host-only file/index journal crash probe; not product storage.

The parent controls its temporary root and runs one writer at a time. The
payload and index are public placeholders, not encrypted vault metadata.
"""
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile

STEPS = ('registered', 'partial', 'fsynced', 'verified', 'renamed',
         'published', 'index_update', 'committed')
OLD = b'synthetic old ciphertext'
NEW = b'synthetic new ciphertext'


def connect(root):
    db = sqlite3.connect(root / 'index.sqlite')
    db.execute('PRAGMA journal_mode=WAL')
    db.execute('PRAGMA synchronous=FULL')
    return db


def setup(root):
    (root / 'old.enc').write_bytes(OLD)
    db = connect(root)
    db.execute('CREATE TABLE objects (id INTEGER PRIMARY KEY, name TEXT NOT NULL)')
    db.execute('CREATE TABLE operations (id INTEGER PRIMARY KEY, state TEXT NOT NULL)')
    db.execute('INSERT INTO objects VALUES (1, ?)', ('old.enc',))
    db.commit()
    db.close()


def worker(root, stop):
    def crash(step):
        if stop == step:
            os._exit(73)
    db = connect(root)
    db.execute('INSERT INTO operations VALUES (1, ?)', ('staging',))
    db.commit()
    crash('registered')
    with (root / 'new.partial').open('xb') as output:
        output.write(NEW[:8])
        output.flush()
        crash('partial')
        output.write(NEW[8:])
        output.flush()
        os.fsync(output.fileno())
    crash('fsynced')
    db.execute('UPDATE operations SET state=? WHERE id=1', ('verified',))
    db.commit()
    crash('verified')
    os.replace(root / 'new.partial', root / 'new.enc')
    crash('renamed')
    directory = os.open(root, os.O_RDONLY)
    try:
        os.fsync(directory)
    finally:
        os.close(directory)
    db.execute('UPDATE operations SET state=? WHERE id=1', ('published',))
    db.commit()
    crash('published')
    db.execute('BEGIN IMMEDIATE')
    db.execute('UPDATE objects SET name=? WHERE id=1', ('new.enc',))
    db.execute('UPDATE operations SET state=? WHERE id=1', ('committed',))
    crash('index_update')
    db.commit()
    crash('committed')
    db.close()


def recover(root):
    # Isolated single-writer fixture only: no general directory traversal.
    db = connect(root)
    try:
        db.execute('BEGIN IMMEDIATE')
        current = db.execute('SELECT name FROM objects WHERE id=1').fetchone()[0]
        if current not in ('old.enc', 'new.enc'):
            raise RuntimeError('unexpected index reference')
        current_path = root / current
        expected = OLD if current == 'old.enc' else NEW
        if not current_path.is_file() or current_path.read_bytes() != expected:
            raise RuntimeError('committed object missing or incomplete')
        for name in ('new.partial', 'new.enc'):
            if name != current:
                (root / name).unlink(missing_ok=True)
        db.execute('DELETE FROM operations WHERE id=1')
        db.commit()
        return current
    finally:
        db.close()


def main():
    if len(sys.argv) == 4 and sys.argv[1] == '--worker':
        worker(Path(sys.argv[2]), sys.argv[3])
        return
    for step in STEPS:
        with tempfile.TemporaryDirectory(prefix='docsafe-journal-probe-') as temp:
            root = Path(temp)
            setup(root)
            result = subprocess.run([sys.executable, __file__, '--worker', str(root), step])
            if result.returncode != 73:
                raise RuntimeError('worker did not stop at ' + step)
            current = recover(root)
            expected = 'new.enc' if step == 'committed' else 'old.enc'
            if current != expected or (root / 'old.enc').read_bytes() != OLD:
                raise RuntimeError('invalid recovery at ' + step)
            if recover(root) != expected:
                raise RuntimeError('recovery not repeatable at ' + step)
    for fault in ('missing', 'corrupt'):
        with tempfile.TemporaryDirectory(prefix='docsafe-journal-fault-') as temp:
            root = Path(temp)
            setup(root)
            (root / 'new.partial').write_bytes(b'preserve evidence')
            if fault == 'missing':
                (root / 'old.enc').unlink()
            else:
                (root / 'old.enc').write_bytes(b'corrupt')
            try:
                recover(root)
            except RuntimeError:
                pass
            else:
                raise RuntimeError('recovery accepted ' + fault + ' committed data')
            if (root / 'new.partial').read_bytes() != b'preserve evidence':
                raise RuntimeError('recovery destroyed evidence after ' + fault)
    print('PASS: 8 journal exit points, repeated recovery, missing/corrupt preservation')


if __name__ == '__main__':
    main()
