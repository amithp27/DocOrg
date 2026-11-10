@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('replacing a lock-file path allows another process to lock a different file', () async {
    final root = await Directory.systemTemp.createTemp('docsafe-lock-replace-');
    final path = '${root.path}/synthetic.lock';
    final oldPath = '${root.path}/old.lock';
    final worker = File('test/support/synthetic_lock_worker.dart').absolute;
    RandomAccessFile? first;
    try {
      first = await File(path).open(mode: FileMode.append);
      await first.lock(FileLock.exclusive);
      await File(path).rename(oldPath);
      await File(path).writeAsBytes([]);
      final replacement = await Process.run(Platform.resolvedExecutable, [
        worker.path,
        path,
      ]);
      final original = await Process.run(Platform.resolvedExecutable, [
        worker.path,
        oldPath,
      ]);
      expect(replacement.exitCode, 0);
      expect(original.exitCode, 73);
    } finally {
      await first?.close();
      if (await root.exists()) await root.delete(recursive: true);
    }
  }, skip: !(Platform.isMacOS || Platform.isLinux));
  test('native advisory lock is process-scoped and another close releases it', () async {
    final root = await Directory.systemTemp.createTemp('docsafe-lock-proof-');
    final path = '${root.path}/synthetic.lock';
    final worker = File('test/support/synthetic_lock_worker.dart').absolute;
    RandomAccessFile? first, second;
    try {
      first = await File(path).open(mode: FileMode.append);
      await first.lock(FileLock.exclusive);
      second = await File(path).open(mode: FileMode.append);
      // This succeeds on POSIX because both handles belong to the same process.
      await second.lock(FileLock.exclusive);
      final blocked = await Process.run(Platform.resolvedExecutable, [
        worker.path,
        path,
      ]);
      expect(blocked.exitCode, 73);
      // Closing either descriptor releases process locks on macOS/Linux.
      await second.close();
      second = null;
      final released = await Process.run(Platform.resolvedExecutable, [
        worker.path,
        path,
      ]);
      expect(released.exitCode, 0);
    } finally {
      await second?.close();
      await first?.close();
      if (await root.exists()) await root.delete(recursive: true);
    }
  }, skip: !(Platform.isMacOS || Platform.isLinux));
}
