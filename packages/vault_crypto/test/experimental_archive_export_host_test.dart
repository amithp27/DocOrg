@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_archive_export.dart';

import 'support/catalog_archive_fixture.dart';

/// Host-only generated-file adapter, not a production/native provider port.
final class NativeDestination implements ExperimentalArchiveDestination {
  NativeDestination(this.root, this.java, this.classes, this.stop);
  final Directory root, classes;
  final String java, stop;
  RandomAccessFile? writer;
  bool publicationAttempted = false, released = false;
  File get stage => File('${root.path}/candidate.pending');
  File get output => File('${root.path}/candidate.dsafe');
  Future<void> begin() async {
    await stage.create(exclusive: true);
    writer = await stage.open(mode: FileMode.writeOnly);
  }

  @override
  Future<void> append(Uint8List part) async {
    await writer!.writeFrom(part);
  }

  Future<void> command(String mode) async {
    final result = await Process.run(java, [
      '-cp',
      classes.path,
      'ArchiveDestinationWorker',
      root.path,
      mode,
      stop,
    ]);
    if (result.exitCode != 0 ||
        result.stdout.toString().trim() !=
            (mode == 'seal' ? 'SEALED' : 'PUBLISHED'))
      throw StateError('Generated native $mode failure (${result.exitCode})');
  }

  @override
  Future<void> finishWrites() async {
    await writer!.flush();
    await writer!.close();
    writer = null;
    await command('seal');
  }

  @override
  Stream<Uint8List> openRead() => stage.openRead().map(Uint8List.fromList);
  @override
  Future<void> publish() async {
    publicationAttempted = true;
    await command('publish');
  }

  @override
  Future<void> interrupt() async {
    await writer?.close();
    writer = null;
  }

  @override
  Future<void> abort() async {
    if (publicationAttempted)
      throw StateError('Never abort attempted publication');
    await interrupt();
    if (await stage.exists()) await stage.delete();
  }

  @override
  Future<void> release() async {
    await interrupt();
    released = true;
  }
}

void main() {
  test('native archive readback/no-overwrite survives four publication process exits', () async {
    final sodium = await SodiumSumoInit.init(),
        repo = Directory.current.parent.parent;
    final temp = await Directory.systemTemp.createTemp('docsafe-export-proof-');
    final root = Directory(await temp.resolveSymbolicLinks());
    final classes = await Directory('${root.path}/classes').create();
    final java = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final data = await fixture(sodium);
    try {
      final compilation = await Process.run('$java/javac', [
        '-Xlint:all',
        '-d',
        classes.path,
        '${repo.path}/tools/storage-proof/ArchiveDestinationWorker.java',
      ]);
      expect(compilation.exitCode, 0, reason: '${compilation.stderr}');
      final expected = Uint8List.fromList(
        data.archive.expand((b) => b).toList(),
      );
      for (final stop in [
        'none',
        'linked',
        'link_synced',
        'stage_removed',
        'published',
        'collision',
      ]) {
        final target = await Directory('${root.path}/$stop').create();
        final prior = File('${target.path}/prior-good.dsafe');
        await prior.writeAsBytes([1, 2, 3], flush: true);
        final port = NativeDestination(target, '$java/java', classes, stop);
        await port.begin();
        if (stop == 'collision')
          await port.output.writeAsBytes([9, 8, 7], flush: true);
        var pinsReleased = false;
        final operation = ExperimentalArchiveExport(
          sodium: sodium,
          destination: port,
          openArchive: () => Stream.fromIterable(data.archive),
          cancelSource: () async {},
          releaseSource: () async {
            expect(port.released, isTrue);
            pinsReleased = true;
          },
        );
        if (stop == 'none') {
          final receipt = await operation.start();
          expect(receipt.bytes, expected.length);
          expect(operation.phase, ExperimentalExportPhase.complete);
        } else {
          await expectLater(
            operation.start(),
            throwsA(
              isA<ExperimentalExportFailure>()
                  .having(
                    (e) => e.publicationAttempted,
                    'publicationAttempted',
                    true,
                  )
                  .having((e) => e.cleanupRequired, 'cleanupRequired', false),
            ),
          );
          expect(
            operation.phase,
            ExperimentalExportPhase.reconciliationRequired,
          );
        }
        expect(pinsReleased, isTrue);
        expect(await prior.readAsBytes(), [1, 2, 3]);
        expect(
          await port.output.readAsBytes(),
          stop == 'collision' ? [9, 8, 7] : expected,
        );
        if (stop == 'linked' || stop == 'link_synced' || stop == 'collision') {
          expect(
            await port.stage.readAsBytes(),
            expected,
            reason: 'Retain exact incomplete owner',
          );
        } else {
          expect(await port.stage.exists(), isFalse);
        }
      }
    } finally {
      data.recovery.dispose();
      await temp.delete(recursive: true);
    }
  });
}
