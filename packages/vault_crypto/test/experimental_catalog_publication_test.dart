@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List _id(int n) => Uint8List(16)..[15] = n;
String _hex(Uint8List v) =>
    v.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

final class _Sink implements ExperimentalPlaintextQuarantine {
  int seen = 0;
  @override
  Future<void> append(Uint8List bytes) async {
    if (bytes.any((x) => x != 7))
      throw StateError('Unexpected synthetic plaintext');
    seen += bytes.length;
  }

  @override
  Future<void> discard() async {}
}

final class _Worker {
  _Worker(this.process)
    : lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      ) {
    error = process.stderr.transform(utf8.decoder).join();
  }
  final Process process;
  final StreamIterator<String> lines;
  late final Future<String> error;
  Future<String> line() async {
    if (!await lines.moveNext().timeout(const Duration(seconds: 15)))
      throw StateError('Worker exited: ${await error}');
    return lines.current;
  }

  Future<String> command(String text) async {
    process.stdin.writeln(text);
    await process.stdin.flush();
    return line();
  }

  Future<void> close() async {
    process.stdin.writeln('quit');
    await process.stdin.close();
    await process.exitCode.timeout(const Duration(seconds: 15));
    await lines.cancel();
    await error;
  }
}

void main() {
  test('authenticated catalogs join native publication and preserve old or new state across process exits', () async {
    final sodium = await SodiumSumoInit.init();
    final repo = Directory('../..').absolute;
    final java = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final temporary = await Directory.systemTemp.createTemp(
      'docsafe-catalog-publication-',
    );
    final classes = await Directory('${temporary.path}/classes').create();
    final root = sodium.secureRandom(32), content = sodium.secureRandom(32);
    ExperimentalWalletCatalogSession? session;
    _Worker? worker;
    try {
      final compile = await Process.run('$java/javac', [
        '-Xlint:all',
        '-d',
        classes.path,
        '${repo.path}/apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
        '${repo.path}/tools/storage-proof/CatalogPublicationWorker.java',
      ]);
      expect(compile.exitCode, 0, reason: '${compile.stderr}');
      for (final stop in ['head_synced', 'head_renamed', 'none', 'cancel']) {
        final scenario = await Directory('${temporary.path}/$stop').create();
        final store = await Directory('${scenario.path}/store').create();
        final fixtures = await Directory('${scenario.path}/fixtures').create();
        session = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: _id(10),
        );
        final before = session.seal(
          snapshotId: _id(11),
          catalogId: _id(2),
          documents: [],
        );
        final wire = await ExperimentalStreamPipeline.encrypt(
          sodium: sodium,
          key: content,
          context: ExperimentalPayloadContext(
            vaultId: _id(10),
            documentId: _id(1),
            payloadId: _id(3),
          ),
          plaintext: Stream.fromIterable([
            Uint8List(65536)..fillRange(0, 65536, 7),
            Uint8List(4464)..fillRange(0, 4464, 7),
          ]),
          checkActive: () {},
        ).toList();
        final wireBytes = Uint8List.fromList(wire.expand((x) => x).toList());
        final doc = ExperimentalCatalogDocument(
          documentId: _id(1),
          name: 'Synthetic custom scan',
          kind: ExperimentalDocumentKind.custom,
          createdAtUtc: DateTime.utc(2026, 11, 10),
          personIds: {'self'},
          assets: [
            ExperimentalCatalogAsset(
              payloadId: _id(3),
              ciphertextBytes: wireBytes.length,
              digest: sodium.crypto.genericHash.call(
                message: wireBytes,
                outLen: 32,
              ),
              contentKey: content,
            ),
          ],
        );
        final after = session.seal(
          snapshotId: _id(12),
          catalogId: _id(4),
          documents: [doc],
        );
        Future<void> fixture(int id, Uint8List bytes) =>
            File('${fixtures.path}/${_hex(_id(id))}.cipher')
                .writeAsBytes(bytes)
                .then((_) {});
        await fixture(2, before.catalog);
        await fixture(3, wireBytes);
        await fixture(4, after.catalog);
        await File('${fixtures.path}/next.head').writeAsBytes(before.head);
        // Seed using same owned native code. No root/content keys enter Java/files.
        worker = _Worker(
          await Process.start('$java/java', [
            '-cp',
            classes.path,
            'CatalogPublicationWorker',
            store.path,
            fixtures.path,
            'none',
          ]),
        );
        expect(await worker.line(), 'READY');
        expect(await worker.command('install ${_hex(_id(2))}'), 'INSTALLED');
        final empty = session.openCatalog(
          session.openHead(before.head),
          before.catalog,
        );
        final emptyProof = await session.verifyAll(
          empty,
          readCiphertext: (_) =>
              throw StateError('Unexpected empty dependency'),
          createQuarantine: _Sink.new,
        );
        expect(session.headForCommit(emptyProof, before.head), before.head);
        expect(await worker.command('commit'), 'COMMITTED');
        await worker.close();
        worker = null;
        await File('${fixtures.path}/expected.head').writeAsBytes(before.head);
        await File('${fixtures.path}/next.head').writeAsBytes(after.head);
        worker = _Worker(
          await Process.start('$java/java', [
            '-cp',
            classes.path,
            'CatalogPublicationWorker',
            store.path,
            fixtures.path,
            stop == 'cancel' ? 'none' : stop,
          ]),
        );
        expect(await worker.line(), 'READY');
        for (final id in [3, 4])
          expect(await worker.command('install ${_hex(_id(id))}'), 'INSTALLED');
        expect(await File('${store.path}/head.enc').readAsBytes(), before.head);
        final catalogBytes = await File('${store.path}/${_hex(_id(4))}.enc')
            .readAsBytes();
        final catalog = session.openCatalog(
          session.openHead(after.head),
          catalogBytes,
        );
        final proof = await session.verifyAll(
          catalog,
          readCiphertext: (id) =>
              File('${store.path}/${_hex(id)}.enc')
                  .openRead()
                  .map(Uint8List.fromList),
          createQuarantine: _Sink.new,
        );
        expect(session.headForCommit(proof, after.head), after.head);
        if (stop == 'cancel') {
          expect(await worker.command('cancel'), 'CANCELLED');
          expect(await worker.command('commit'), 'REJECTED');
          await worker.close();
          worker = null;
        } else if (stop == 'none') {
          expect(await worker.command('commit'), 'COMMITTED');
          await worker.close();
          worker = null;
        } else {
          worker.process.stdin.writeln('commit');
          await worker.process.stdin.flush();
          expect(
            await worker.process.exitCode.timeout(const Duration(seconds: 15)),
            73,
          );
          await worker.lines.cancel();
          await worker.error;
          worker = null;
        }
        session.close(); // Dispose original opened content handles before recovery.
        session = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: _id(10),
        );
        final current = await File('${store.path}/head.enc').readAsBytes();
        final committed = stop == 'head_renamed' || stop == 'none';
        expect(current, committed ? after.head : before.head);
        final head = session.openHead(current);
        final bytes = await File('${store.path}/${_hex(head.catalogId)}.enc')
            .readAsBytes();
        final recovered = session.openCatalog(head, bytes);
        final recoveredProof = await session.verifyAll(
          recovered,
          readCiphertext: (id) =>
              File('${store.path}/${_hex(id)}.enc')
                  .openRead()
                  .map(Uint8List.fromList),
          createQuarantine: _Sink.new,
        );
        expect(session.headForCommit(recoveredProof, current), current);
        expect(
          session.documents(recovered).map((d) => d.name),
          committed ? ['Synthetic custom scan'] : isEmpty,
        );
        expect(
          await File('${store.path}/${_hex(_id(2))}.enc').exists(),
          isTrue,
        );
        session.close();
        session = null;
      }
    } finally {
      if (worker != null) {
        worker.process.kill(ProcessSignal.sigkill);
        await worker.process.exitCode;
        await worker.lines.cancel();
      }
      session?.close();
      content.dispose();
      root.dispose();
      await temporary.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
