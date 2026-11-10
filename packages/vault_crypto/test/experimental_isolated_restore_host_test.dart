@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'support/catalog_archive_fixture.dart';

final class NativeStore implements ExperimentalSyntheticCiphertextStore {
  NativeStore(this.root, this.fixtures, this.process)
    : lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      ) {
    errors = process.stderr.drain<void>();
  }
  final Directory root, fixtures;
  final Process process;
  final StreamIterator<String> lines;
  late final Future<void> errors;
  bool closed = false;
  @override
  void Function()? onRevoked;
  @override
  String get fixtureId => root.path;
  Future<String> line() async {
    if (!await lines.moveNext().timeout(const Duration(seconds: 15)))
      throw StateError('Native process exited');
    return lines.current;
  }

  Future<String> command(String command) async {
    process.stdin.writeln(command);
    await process.stdin.flush();
    return line();
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    final output = File('${fixtures.path}/${hex(id)}.cipher').openWrite();
    try {
      await output.addStream(ciphertext);
      await output.flush();
    } finally {
      await output.close();
    }
    if (await command('install ${hex(id)}') != 'INSTALLED')
      throw StateError('Native install rejected');
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) =>
      File('${root.path}/${hex(id)}.enc').openRead().map(Uint8List.fromList);
  @override
  Future<Uint8List?> readHead() async {
    final file = File('${root.path}/head.enc');
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    if (expected != null)
      await File('${fixtures.path}/expected.head')
          .writeAsBytes(expected, flush: true);
    await File('${fixtures.path}/next.head').writeAsBytes(next, flush: true);
    if (await command('commit') != 'COMMITTED')
      throw StateError('Native publication uncertain');
  }

  @override
  Future<void> cancel() async {
    await command('cancel');
    onRevoked?.call();
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    try {
      process.stdin.writeln('quit');
      await process.stdin.flush();
    } catch (_) {
      /* Expected after synthetic exit. */
    }
    try {
      await process.exitCode.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode;
      rethrow;
    } finally {
      await lines.cancel();
      await errors;
    }
  }
}

final class Discard implements ExperimentalPlaintextQuarantine {
  @override
  Future<void> append(Uint8List bytes) async {}
  @override
  Future<void> discard() async {}
}

void main() {
  test('isolated restore joins native publication and reconciles selected process exits', () async {
    final repo = Directory.current.parent.parent;
    final java = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final temp = await Directory.systemTemp.createTemp(
      'docsafe-isolated-restore-',
    );
    final sodium = await SodiumSumoInit.init();
    final source = await fixture(sodium);
    NativeStore? active;
    try {
      final classes = await Directory('${temp.path}/classes').create();
      final compiled = await Process.run('$java/javac', [
        '-Xlint:all',
        '-d',
        classes.path,
        '${repo.path}/apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
        '${repo.path}/tools/storage-proof/CatalogPublicationWorker.java',
      ]);
      expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
      final original = await Directory('${temp.path}/original').create();
      final sentinel = File('${original.path}/head.enc');
      await sentinel.writeAsBytes([7, 8, 9], flush: true);
      for (final stop in ['none', 'head_synced', 'head_renamed', 'truncated']) {
        final root = await Directory('${temp.path}/restore-$stop').create();
        final fixtures = await Directory('${temp.path}/fixtures-$stop')
            .create();
        Future<NativeStore> open(String boundary) async {
          final store = NativeStore(
            root,
            fixtures,
            await Process.start('$java/java', [
              '-cp',
              classes.path,
              'CatalogPublicationWorker',
              root.path,
              fixtures.path,
              boundary,
            ]),
          );
          active = store;
          expect(await store.line(), 'READY');
          return store;
        }

        var cleaned = false;
        final chunks = source.archive.map(Uint8List.fromList).toList();
        if (stop == 'truncated')
          chunks[chunks.length - 1] = Uint8List.fromList(
            chunks.last.sublist(0, chunks.last.length - 1),
          );
        final result = restoreExperimentalCatalogArchive(
          sodium: sodium,
          recoveryKey: source.recovery,
          expectedVaultId: id(20),
          expectedSnapshotId: id(21),
          expectedEnvelopeId: id(1),
          archive: Stream.fromIterable(chunks),
          createIsolated: () => open(stop),
          checkActive: () {},
          cleanupIncomplete: (_) async {
            cleaned = true;
            await root.delete(recursive: true);
          },
        );
        if (stop == 'none') {
          expect(await result, root.path);
        } else if (stop == 'truncated') {
          await expectLater(result, throwsFormatException);
        } else {
          await expectLater(
            result,
            throwsA(isA<ExperimentalRestoreNeedsReconciliation>()),
          );
        }
        await active?.close();
        active = null;
        expect(await sentinel.readAsBytes(), [7, 8, 9]);
        expect(cleaned, stop == 'truncated');
        if (stop == 'truncated') {
          expect(await root.exists(), isFalse);
          continue;
        }
        final reopened = await open('none');
        final current = await reopened.readHead();
        if (stop == 'head_synced') {
          expect(current, isNull);
        } else {
          expect(current, source.head);
          final rootKey = ExperimentalRecoveryEnvelope.unwrap(
            sodium: sodium,
            recoveryKey: source.recovery,
            expectedVaultId: id(20),
            expectedEnvelopeId: id(1),
            encoded: source.envelope,
          );
          final keys = ExperimentalWalletCatalogSession.open(
            sodium: sodium,
            rootKey: rootKey,
            vaultId: id(20),
          );
          rootKey.dispose();
          try {
            final head = keys.openHead(current!);
            final catalog = await File(
              '${root.path}/${hex(head.catalogId)}.enc',
            ).readAsBytes();
            final opened = keys.openCatalog(head, catalog);
            final verified = await keys.verifyAll(
              opened,
              readCiphertext: reopened.readObject,
              createQuarantine: Discard.new,
            );
            expect(keys.headForCommit(verified, current), current);
            expect(keys.documents(opened).length, 2);
          } finally {
            keys.close();
          }
        }
        await reopened.close();
        active = null;
      }
    } finally {
      await active?.close();
      source.recovery.dispose();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
