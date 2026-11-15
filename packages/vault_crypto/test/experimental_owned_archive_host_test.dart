@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

void main() {
  late Directory temp, root, classes;
  late String java;
  setUpAll(() async {
    final repo = Directory.current.parent.parent;
    temp = await Directory.systemTemp.createTemp('docsafe-owned-archive-');
    root = Directory(await temp.resolveSymbolicLinks());
    classes = await Directory('${root.path}/classes').create();
    java = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final result = await Process.run('$java/javac', [
      '-Xlint:all',
      '-d',
      classes.path,
      '${repo.path}/apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
      '${repo.path}/apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalOwnedArchive.java',
      '${repo.path}/tools/storage-proof/OwnedArchiveProof.java',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });
  tearDownAll(() async {
    await temp.delete(recursive: true);
  });
  Future<ProcessResult> run(Directory folder, String stop) => Process.run(
    '$java/java',
    ['-cp', classes.path, 'OwnedArchiveProof', folder.path, stop],
  );
  test('actual owned archive helper enforces stage readback cancellation ownership and no-overwrite', () async {
    final target = await Directory('${root.path}/boundaries').create();
    final result = await run(target, 'boundaries');
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(
      result.stdout.toString().trim(),
      'PASS_NATIVE_OWNED_ARCHIVE cases=11',
    );
  });
  test('owned archive process exits retain exact old candidate and published bytes', () async {
    const id = '00000000000000000000000000000001';
    final expected = Uint8List.fromList(List.generate(196625, (i) => i % 251));
    for (final stop in [
      'none',
      'archive_created',
      'archive_chunk_written',
      'archive_data_synced',
      'archive_sealed',
      'archive_before_link',
      'archive_linked',
      'archive_link_synced',
      'archive_stage_removed',
      'archive_published',
    ]) {
      final target = await Directory('${root.path}/$stop').create();
      final sentinel = File('${target.path}/previous.dsafe');
      await sentinel.writeAsBytes([1, 2, 3], flush: true);
      final result = await run(target, stop);
      expect(
        result.exitCode,
        stop == 'none' ? 0 : 73,
        reason: '${result.stderr}',
      );
      expect(await sentinel.readAsBytes(), [1, 2, 3]);
      final stage = File('${target.path}/$id.backup.pending'),
          published = File('${target.path}/$id.dsafe');
      final visible = [
        'none',
        'archive_linked',
        'archive_link_synced',
        'archive_stage_removed',
        'archive_published',
      ].contains(stop);
      expect(await published.exists(), visible);
      if (visible) expect(await published.readAsBytes(), expected);
      final removed = [
        'none',
        'archive_stage_removed',
        'archive_published',
      ].contains(stop);
      expect(await stage.exists(), !removed);
      if (!removed) {
        final bytes = await stage.readAsBytes();
        final length = stop == 'archive_created'
            ? 0
            : stop == 'archive_chunk_written'
            ? 65536
            : 196625;
        expect(bytes.length, length);
        expect(bytes, expected.sublist(0, length));
      }
      // Fresh owner/restart must not infer cleanup authority over an old stage
      // from its filename. Coordinator lock is harmless and never a payload.
      expect(await File('${target.path}/coordinator.lock').exists(), isTrue);
    }
  });
}
