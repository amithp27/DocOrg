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
  test('rename and owner edits persist Updated without changing creation, originals or untouched records', () async {
    final before = await list();
    final original = before.documents.first;
    final retained = {
      for (final e in store.files.entries) e.key: Uint8List.fromList(e.value),
    };
    await renameExperimentalDocument(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: store,
      expectedHead: before.head,
      documentId: original.documentId,
      name: 'Edited name',
      personIds: {'self'},
      registerKeyRevocation: (_) {},
    );
    final after = await list();
    final changed = after.documents.singleWhere(
      (d) => hex(d.documentId) == hex(original.documentId),
    );
    expect(changed.updatedAtUtc, isNotNull);
    expect(changed.updatedAtUtc!.isBefore(changed.createdAtUtc), isFalse);
    expect(changed.createdAtUtc, original.createdAtUtc);
    expect(changed.personIds, {'self'});
    expect(changed.payloadIds, original.payloadIds);
    expect(
      after.documents
          .singleWhere((d) => hex(d.documentId) != hex(original.documentId))
          .updatedAtUtc,
      isNull,
    );
    for (final e in retained.entries) {
      expect(store.files[e.key], e.value);
    }
    await renameExperimentalDocument(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: store,
      expectedHead: after.head,
      documentId: changed.documentId,
      name: changed.name,
      personIds: changed.personIds,
      registerKeyRevocation: (_) {},
    );
    expect(
      (await list()).documents
          .singleWhere((d) => hex(d.documentId) == hex(original.documentId))
          .updatedAtUtc,
      changed.updatedAtUtc,
    );
  });
  test(
    'clock rollback cannot decrease Updated during rename or re-upload',
    () async {
      final before = await list();
      final selected = before.documents.first;
      final future = DateTime.utc(2050);
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        final opened = keys.openCatalog(
          keys.openHead(before.head),
          store.files[hex(keys.openHead(before.head).catalogId)]!,
        );
        final docs = [
          for (final d in keys.documents(opened))
            if (hex(d.documentId) != hex(selected.documentId))
              d
            else
              ExperimentalCatalogDocument(
                documentId: d.documentId,
                name: d.name,
                kind: d.kind,
                createdAtUtc: d.createdAtUtc,
                updatedAtUtc: future,
                personIds: d.personIds,
                assets: d.assets,
                customTypeName: d.customTypeName,
              ),
        ];
        final seeded = keys.seal(
          snapshotId: id(50),
          catalogId: id(51),
          documents: docs,
          previousHead: before.head,
          household: keys.household(opened),
          trips: keys.trips(opened),
          recovery: keys.recovery(opened),
        );
        expect(store.files.containsKey(hex(id(51))), isFalse);
        store.files[hex(id(51))] = seeded.catalog;
        store.head = seeded.head;
      } finally {
        keys.close();
      }
      var current = await list();
      await renameExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: current.head,
        documentId: selected.documentId,
        name: 'Clock rollback name',
        registerKeyRevocation: (_) {},
      );
      current = await list();
      var doc = current.documents.singleWhere(
        (d) => hex(d.documentId) == hex(selected.documentId),
      );
      expect(doc.updatedAtUtc, future);
      await replaceExperimentalDocumentAsset(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3, 4, 5])),
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: current.head,
        registerKeyRevocation: (_) {},
      );
      doc = (await list()).documents.singleWhere(
        (d) => hex(d.documentId) == hex(selected.documentId),
      );
      expect(doc.updatedAtUtc, future);
      expect(doc.createdAtUtc, selected.createdAtUtc);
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
      final original = Uint8List.fromList(store.head!);
      store.head = null;
      await expectLater(list(), throwsStateError);
      store.head = Uint8List.fromList(original)..[4] ^= 1;
      final unsupported = Uint8List.fromList(store.head!);
      await expectLater(list(), throwsA(anything));
      expect(store.head, unsupported);
      expect(store.files, isNotEmpty);
    },
  );
}
