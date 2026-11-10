import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/document_store_fixture.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late Store store;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    root = sodium.secureRandom(32);
    store = Store();
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final empty = keys.seal(
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
      );
      store.head = empty.head;
      store.files[hex(id(3))] = empty.catalog;
    } finally {
      keys.close();
    }
    for (var n = 1; n <= 2; n++)
      await importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        plaintext: Stream.value(Uint8List(3)..fillRange(0, 3, 7)),
        sourceDisplayName: 'source.pdf',
        friendlyName: n == 1 ? 'Shared policy' : 'Travel ticket',
        kind: ExperimentalDocumentKind.insurance,
        personIds: n == 1 ? {'self', 'family'} : {'family'},
        knownPeople: {'self', 'family'},
        registerKeyRevocation: (_) {},
        now: () => DateTime.utc(2026, 1, n),
      );
  });
  tearDown(() => root.dispose());
  Future<ExperimentalDocumentList> list({
    String query = '',
    String? person,
    bool newest = true,
  }) => readExperimentalWalletDocuments(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: store,
    registerKeyRevocation: (_) {},
    query: query,
    personId: person,
    personLabels: {'self': 'Me', 'family': 'Asha'},
    newestFirst: newest,
  );
  Future<void> remove(ExperimentalStoredDocument doc, Uint8List head) =>
      deleteExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        documentId: doc.documentId,
        expectedHead: head,
        registerKeyRevocation: (_) {},
      );
  test(
    'list/search/sort authenticate metadata without reading original files',
    () async {
      store.reads.clear();
      final all = await list();
      expect(all.documents.map((d) => d.name), [
        'Travel ticket',
        'Shared policy',
      ]);
      expect(store.reads.length, 1);
      expect((await list(newest: false)).documents.map((d) => d.name), [
        'Shared policy',
        'Travel ticket',
      ]);
      expect((await list(query: 'ASHA')).documents.length, 2);
      expect(
        (await list(query: 'shared')).documents.single.name,
        'Shared policy',
      );
      expect(
        (await list(person: 'self')).documents.single.name,
        'Shared policy',
      );
      expect(all.documents.last.personIds, {'self', 'family'});
      all.head[0] ^= 1;
      all.documents.first.documentId[0] ^= 1;
      expect(
        (await list()).documents.first.documentId,
        all.documents.first.documentId,
      );
    },
  );
  test(
    'logical deletion updates only the catalog and retains all previous bytes',
    () async {
      final before = await list();
      final retained = {
        for (final e in store.files.entries) e.key: Uint8List.fromList(e.value),
      };
      final installs = store.installs;
      await remove(before.documents.first, before.head);
      final after = await list();
      expect(after.documents.single.name, 'Shared policy');
      expect(store.installs, installs + 1);
      expect(store.files.length, retained.length + 1);
      for (final e in retained.entries) expect(store.files[e.key], e.value);
      expect(after.documents.single.createdAtUtc, DateTime.utc(2026, 1, 1));
    },
  );
  test('stale delete confirmation refuses all writes', () async {
    final old = await list();
    await remove(old.documents.first, old.head);
    final installs = store.installs,
        commits = store.commits,
        head = Uint8List.fromList(store.head!);
    await expectLater(remove(old.documents.last, old.head), throwsStateError);
    expect(store.installs, installs);
    expect(store.commits, commits);
    expect(store.head, head);
  });
  test(
    'ambiguous delete is retained and can be reconciled from the new head',
    () async {
      final before = await list();
      store.failAfterCommit = true;
      await expectLater(
        remove(before.documents.first, before.head),
        throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
      );
      expect((await list()).documents.single.name, 'Shared policy');
      expect(store.commits, 3);
    },
  );
  test(
    'missing or unsupported catalog never becomes an empty wallet',
    () async {
      final original=Uint8List.fromList(store.head!);
      store.head = null;
      await expectLater(list(), throwsStateError);
      store.head=Uint8List.fromList(original)..[4]^=1;
      final unsupported=Uint8List.fromList(store.head!);
      await expectLater(list(), throwsA(anything));
      expect(store.head,unsupported);expect(store.files,isNotEmpty);
    },
  );
}
