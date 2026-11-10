@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_isolated_restore_host_test.dart' show NativeStore;

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class Sink implements ExperimentalPlaintextQuarantine {
  int seen = 0;
  @override
  Future<void> append(Uint8List bytes) async {
    expect(bytes.every((b) => b == 7), isTrue);
    seen += bytes.length;
  }

  @override
  Future<void> discard() async {}
}

void main() {
  test('250 MiB import streams into native storage and reopens without plaintext files', () async {
    final repo = Directory.current.parent.parent;
    final java = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final temporary = await Directory.systemTemp.createTemp(
      'docsafe-import-native-',
    );
    final temp = Directory(await temporary.resolveSymbolicLinks());
    final sodium = await SodiumSumoInit.init(), root = sodium.secureRandom(32);
    NativeStore? store;
    ExperimentalWalletCatalogSession? keys;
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
      final directory = await Directory('${temp.path}/store').create();
      final fixtures = await Directory('${temp.path}/cipher-fixtures').create();
      Future<NativeStore> open() async {
        final next = NativeStore(
          directory,
          fixtures,
          await Process.start('$java/java', [
            '-cp',
            classes.path,
            'CatalogPublicationWorker',
            directory.path,
            fixtures.path,
            'none',
          ]),
        );
        expect(await next.line(), 'READY');
        return next;
      }

      store = await open();
      keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      final empty = keys.seal(
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
      );
      await store.installObject(id(3), Stream.value(empty.catalog));
      await store.commitHead(null, empty.head);
      keys.close();
      keys = null;
      Stream<Uint8List> source() async* {
        for (var i = 0; i < 32000; i++)
          yield Uint8List(8192)..fillRange(0, 8192, 7);
      }

      final result = await importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        plaintext: source(),
        sourceDisplayName: 'generated.bin',
        friendlyName: 'Generated 250 MiB',
        kind: ExperimentalDocumentKind.insurance,
        personIds: {'self', 'family'},
        knownPeople: {'self', 'family'},
        registerKeyRevocation: (_) {},
      );
      expect(result.plaintextBytes, 250 * 1024 * 1024);
      await store.close();
      store = await open();
      keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      final current = await store.readHead();
      final head = keys.openHead(current!);
      final catalog = await File('${directory.path}/${hex(head.catalogId)}.enc')
          .readAsBytes();
      final opened = keys.openCatalog(head, catalog),
          doc = keys.documents(opened).single;
      expect(doc.name, 'Generated 250 MiB');
      expect(doc.personIds, {'self', 'family'});
      expect(doc.assets.single.ciphertextBytes, 250 * 1024 * 1024 + 84037);
      final sink = Sink();
      final proof = await keys.verifyAll(
        opened,
        readCiphertext: store.readObject,
        createQuarantine: () => sink,
      );
      expect(keys.headForCommit(proof, current), current);
      expect(sink.seen, 250 * 1024 * 1024);
      expect(
        await File('${directory.path}/${hex(id(3))}.enc').readAsBytes(),
        empty.catalog,
      );
      final paths = await directory
          .list()
          .map((e) => e.path.split('/').last)
          .toList();
      expect(
        paths.every(
          (p) =>
              p == 'coordinator.lock' ||
              p == 'head.enc' ||
              RegExp(r'^[0-9a-f]{32}\.enc$').hasMatch(p),
        ),
        isTrue,
      );
    } finally {
      keys?.close();
      await store?.close();
      root.dispose();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
