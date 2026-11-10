#!/usr/bin/env python3
"""Synthetic host-only process-crash probe; not a production storage adapter.

Creates its own temporary directory. No user documents, vaults or secrets.
This cannot establish OS/power-loss durability, Android behavior, directory
security, multiwriter locking or a secure atomic file-plus-database transaction.
"""
import argparse
import os
import multiprocessing as mp
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile

OLD = b'synthetic-old-ciphertext'
NEW = b'synthetic-new-ciphertext'
STEPS = ('after_create', 'after_partial', 'after_full', 'after_file_sync',
         'after_rename', 'after_dir_sync', 'after_index_update', 'after_commit')


def sync_dir(path):
    fd = os.open(path, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def connect(root):
    db = sqlite3.connect(root / 'index.sqlite', timeout=2)
    db.execute('PRAGMA journal_mode=WAL')
    db.execute('PRAGMA synchronous=FULL')
    return db


def initialize(root):
    with open(root / 'old.enc', 'xb') as f:
        f.write(OLD)
        f.flush()
        os.fsync(f.fileno())
    sync_dir(root)
    db = connect(root)
    db.execute('CREATE TABLE objects (id INTEGER PRIMARY KEY, name TEXT NOT NULL)')
    db.execute('INSERT INTO objects VALUES (1, ?)', ('old.enc',))
    db.commit()
    db.close()
    sync_dir(root)


def worker(root, crash_at):
    def crash(label):
        if label == crash_at:
            os._exit(73)
    db = connect(root)
    with open(root / 'new.partial', 'xb') as f:
        crash('after_create')
        f.write(NEW[:8]); f.flush()
        crash('after_partial')
        f.write(NEW[8:]); f.flush()
        crash('after_full')
        os.fsync(f.fileno())
        crash('after_file_sync')
    os.replace(root / 'new.partial', root / 'new.enc')
    crash('after_rename')
    sync_dir(root)
    crash('after_dir_sync')
    db.execute('BEGIN IMMEDIATE')
    db.execute('UPDATE objects SET name=? WHERE id=1', ('new.enc',))
    crash('after_index_update')
    db.commit()
    crash('after_commit')
    db.close()


def inspect(root):
    db = connect(root)
    try:
        if db.execute('PRAGMA integrity_check').fetchone()[0] != 'ok':
            raise RuntimeError('index corruption')
        row = db.execute('SELECT name FROM objects WHERE id=1').fetchone()
        if row is None or row[0] not in ('old.enc', 'new.enc'):
            raise RuntimeError('missing or unexpected index entry')
        path = root / row[0]
        if not path.is_file():
            raise RuntimeError('committed object missing')
        expected = OLD if row[0] == 'old.enc' else NEW
        if path.read_bytes() != expected:
            raise RuntimeError('committed object incomplete')
        return row[0]
    finally:
        db.close()


def competing_writer(root, label, channel):
    """Stage a unique synthetic object, then race a conditional index update."""
    db = None
    try:
        db = connect(root)
        base = db.execute('SELECT name FROM objects WHERE id=1').fetchone()[0]
        name = 'concurrent-' + label + '.enc'
        payload = ('synthetic-' + label).encode()
        with open(root / name, 'xb') as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        sync_dir(root)
        channel.send(('staged', base))
        if channel.recv() != 'go':
            raise RuntimeError('invalid barrier')
        db.execute('BEGIN IMMEDIATE')
        updated = db.execute('UPDATE objects SET name=? WHERE id=1 AND name=?', (name, base)).rowcount
        if updated == 1:
            db.commit()
        else:
            db.rollback()
        channel.send(('result', updated))
    except BaseException as exc:
        channel.send(('error', type(exc).__name__))
    finally:
        if db is not None:
            db.close()
        channel.close()


def concurrent_writer_probe():
    context = mp.get_context('spawn')
    for _ in range(5):
        with tempfile.TemporaryDirectory(prefix='docsafe-concurrency-proof-') as temp:
            root = Path(temp)
            initialize(root)
            parents, processes = [], []
            try:
                for label in ('a', 'b'):
                    parent, child = context.Pipe()
                    process = context.Process(target=competing_writer, args=(root, label, child))
                    process.start()
                    child.close()
                    parents.append(parent)
                    processes.append(process)
                staged = []
                for channel in parents:
                    if not channel.poll(10): raise RuntimeError('writer staging timed out')
                    staged.append(channel.recv())
                if staged != [('staged', 'old.enc'), ('staged', 'old.enc')]:
                    raise RuntimeError('writers did not capture same base')
                for channel in parents: channel.send('go')
                results = []
                for channel in parents:
                    if not channel.poll(10): raise RuntimeError('writer update timed out')
                    results.append(channel.recv())
                if sorted(results) != [('result', 0), ('result', 1)]:
                    raise RuntimeError('expected one winner and one conflict')
                db = connect(root)
                try:
                    name = db.execute('SELECT name FROM objects WHERE id=1').fetchone()[0]
                    if name not in ('concurrent-a.enc', 'concurrent-b.enc'):
                        raise RuntimeError('unexpected winning object')
                    expected = ('synthetic-' + name[len('concurrent-')]).encode()
                    if (root / name).read_bytes() != expected:
                        raise RuntimeError('winning object is incomplete')
                    if (root / 'old.enc').read_bytes() != OLD:
                        raise RuntimeError('prior object changed')
                finally:
                    db.close()
            finally:
                for channel in parents: channel.close()
                for process in processes:
                    process.join(5)
                    if process.is_alive():
                        process.terminate()
                        process.join(5)
                        raise RuntimeError('writer did not exit')
                    if process.exitcode != 0:
                        raise RuntimeError('writer failed')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--worker', type=Path)
    parser.add_argument('--crash-at', choices=STEPS)
    args = parser.parse_args()
    if args.worker:
        worker(args.worker, args.crash_at)
        return
    for step in STEPS:
        with tempfile.TemporaryDirectory(prefix='docsafe-crash-proof-') as temp:
            root = Path(temp)
            initialize(root)
            child = subprocess.run([sys.executable, __file__, '--worker', str(root), '--crash-at', step], check=False)
            if child.returncode != 73:
                raise RuntimeError('unexpected worker result at ' + step)
            current = inspect(root)
            if step == 'after_commit' and current != 'new.enc':
                raise RuntimeError('committed new object was lost')
            if step != 'after_commit' and current != 'old.enc':
                raise RuntimeError('uncommitted object was published')
            # Single-worker test only; production cleanup must prevent races.
            for name in ('new.partial', 'new.enc'):
                if name != current:
                    path = root / name
                    if path.exists(): path.unlink()
            sync_dir(root)
            if inspect(root) != current:
                raise RuntimeError('cleanup changed committed state')
    with tempfile.TemporaryDirectory(prefix='docsafe-missing-proof-') as temp:
        root = Path(temp)
        initialize(root)
        worker(root, None)
        (root / 'new.enc').unlink()
        try:
            inspect(root)
        except RuntimeError as exc:
            if str(exc) != 'committed object missing': raise
        else:
            raise RuntimeError('missing committed object was silently accepted')
    # Two simulated writers capture the same base and stage distinct bytes.
    # The index change is conditional, so the later stale writer cannot win.
    with tempfile.TemporaryDirectory(prefix='docsafe-conflict-proof-') as temp:
        root = Path(temp)
        initialize(root)
        first = connect(root)
        second = connect(root)
        try:
            first_base = first.execute('SELECT name FROM objects WHERE id=1').fetchone()[0]
            second_base = second.execute('SELECT name FROM objects WHERE id=1').fetchone()[0]
            assert first_base == second_base == 'old.enc'
            for name, payload in [('writer-a.enc', b'synthetic-writer-a'), ('writer-b.enc', b'synthetic-writer-b')]:
                with open(root / name, 'xb') as f:
                    f.write(payload)
                    f.flush()
                    os.fsync(f.fileno())
            sync_dir(root)
            first.execute('BEGIN IMMEDIATE')
            assert first.execute('UPDATE objects SET name=? WHERE id=1 AND name=?', ('writer-a.enc', first_base)).rowcount == 1
            first.commit()
            second.execute('BEGIN IMMEDIATE')
            assert second.execute('UPDATE objects SET name=? WHERE id=1 AND name=?', ('writer-b.enc', second_base)).rowcount == 0
            second.rollback()
            assert first.execute('SELECT name FROM objects WHERE id=1').fetchone()[0] == 'writer-a.enc'
            assert (root / 'writer-a.enc').read_bytes() == b'synthetic-writer-a'
            assert (root / 'old.enc').read_bytes() == OLD
        finally:
            first.close()
            second.close()
    concurrent_writer_probe()
    print('PASS: 8 process-exit points, missing-object detection, stale-writer check and 5 two-process races')
    print('Limits: synthetic host process exits and bounded two-writer races only; no power loss, production adapter, encryption, arbitrary concurrency or phone proof')


if __name__ == '__main__':
    main()
