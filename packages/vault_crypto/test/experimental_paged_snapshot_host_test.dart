@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_isolated_restore_host_test.dart' show NativeStore;
import 'support/paged_snapshot_fixture.dart';

void main() {
  test('129 generated files publish and reopen after native coordinator process restart', () async {
    final repo = Directory.current.parent.parent;
    final java = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final temp = await Directory.systemTemp.createTemp(
      'docsafe-paged-publication-',
    );
    final sodium = await SodiumSumoInit.init(),
        fixture = PagedFixture(await SodiumSumoInit.init());
    NativeStore? store;
    ExperimentalPagedWalletSession? session;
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
      final root = await Directory('${temp.path}/store').create(),
          fixtures = await Directory('${temp.path}/fixtures').create();
      Future<NativeStore> open() async {
        final next = NativeStore(
          root,
          fixtures,
          await Process.start('$java/java', [
            '-cp',
            classes.path,
            'CatalogPublicationWorker',
            root.path,
            fixtures.path,
            'none',
          ]),
        );
        expect(await next.line(), 'READY');
        return next;
      }

      store = await open();
      session = fixture.session();
      final docs = await fixture.documents(129);
      await fixture.installPayloads(store);
      final candidate = session.buildSnapshot(
        documents: docs,
        createdAtUtc: DateTime.utc(2026, 11, 18),
        nextObjectId: fixture.nextId,
      );
      await fixture.install(store, candidate);
      var opened = await session.openSnapshot(
        head: candidate.head,
        source: store,
      );
      var proof = await session.verifySnapshot(opened);
      await session.publishSnapshot(
        proof,
        store: store,
        expectedHead: null,
        checkCurrent: () {},
      );
      final oldHead = Uint8List.fromList((await store.readHead())!);
      final original = <String, Uint8List>{};
      await for (final entry in root.list()) {
        if (entry is File && entry.path.endsWith('.enc'))
          original[entry.path] = await entry.readAsBytes();
      }
      opened.close();
      session.close();
      session = null;
      fixture.releaseInputKeys();
      await store.close();
      store = await open();
      session = fixture.session();
      opened = await session.openSnapshot(
        head: (await store.readHead())!,
        source: store,
      );
      expect(opened.documents, hasLength(129));
      await session.verifySnapshot(opened);
      final edit = session.renameDocument(
        snapshot: opened,
        documentId: pagedId(1000),
        name: 'Native generated rename',
        updatedAtUtc: DateTime.utc(2026, 11, 18),
        nextObjectId: fixture.nextId,
      );
      expect(edit.objects, hasLength(3));
      await fixture.install(store, edit);
      final next = await session.openSnapshot(head: edit.head, source: store);
      proof = await session.verifySnapshot(next);
      expect(proof.historySnapshots, 2);
      await session.publishSnapshot(
        proof,
        store: store,
        expectedHead: oldHead,
        checkCurrent: () {},
      );
      for (final entry in original.entries) {
        if (entry.key.endsWith('/head.enc')) continue;
        expect(await File(entry.key).readAsBytes(), entry.value);
      }
      next.close();
      opened.close();
      session.close();
      session = null;
      await store.close();
      store = await open();
      session = fixture.session();
      opened = await session.openSnapshot(
        head: (await store.readHead())!,
        source: store,
      );
      expect(opened.documents.first.name, 'Native generated rename');
      expect((await session.verifySnapshot(opened)).historySnapshots, 2);
      // The legacy reader must refuse the version2 head rather than reset a wallet.
      final legacy = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
      );
      try {
        expect(() => legacy.openHead(edit.head), throwsFormatException);
      } finally {
        legacy.close();
      }
      opened.close();
    } finally {
      session?.close();
      await store?.close();
      fixture.close();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
