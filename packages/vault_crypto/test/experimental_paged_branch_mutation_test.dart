import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_paged_manifest.dart';

import 'support/paged_snapshot_fixture.dart';

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late PagedMemoryStore store;
  late ExperimentalPagedWalletSession s;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    fixture = PagedFixture(sodium);
    store = PagedMemoryStore();
    s = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
  });
  tearDown(() {
    s.close();
    fixture.close();
  });
  Future<Uint8List> root(List<List<ExperimentalPagedReference>> groups) async {
    final refs = <ExperimentalPagedReference>[];
    for (final leaves in groups) {
      final count = leaves.fold<int>(0, (sum, leaf) => sum + leaf.recordCount),
          id = fixture.nextId();
      final branch = s.sealManifest(
        id,
        ExperimentalPagedManifest.branch(
          recordCount: count,
          references: leaves,
        ),
      );
      await store.installObject(id, Stream.value(branch.ciphertext));
      refs.add(
        ExperimentalPagedReference(
          kind: ExperimentalPagedObjectKind.branch,
          objectId: id,
          ciphertextBytes: branch.ciphertext.length,
          digest: branch.digest,
          recordCount: count,
          firstRecordId: leaves.first.firstRecordId,
          lastRecordId: leaves.last.lastRecordId,
        ),
      );
    }
    final id = fixture.nextId(),
        page = s.sealManifest(
          id,
          ExperimentalPagedManifest.root(
            snapshotId: fixture.nextId(),
            createdAtUtc: DateTime.utc(2026),
            recordCount: refs.fold(0, (sum, ref) => sum + ref.recordCount),
            references: refs,
          ),
        );
    await store.installObject(id, Stream.value(page.ciphertext));
    final head = s.sealHead(page),
        proof = await s.verifyTraversal(
          head: head,
          publishedHead: null,
          source: store,
          checkCurrent: () {},
        );
    await s.publishTraversal(
      proof,
      store: store,
      expectedHead: null,
      checkCurrent: () {},
    );
    return head;
  }

  Future<ExperimentalVerifiedPagedTraversal> proof(Uint8List head) =>
      s.verifyTraversal(
        head: head,
        publishedHead: head,
        source: store,
        checkCurrent: () {},
      );
  Future<void> publish(
    ExperimentalPagedSnapshotCandidate candidate,
    Uint8List old,
  ) async {
    await fixture.install(store, candidate);
    final full = await s.verifyTraversal(
      head: candidate.head,
      publishedHead: old,
      source: store,
      checkCurrent: () {},
    );
    await s.publishTraversal(
      full,
      store: store,
      expectedHead: old,
      checkCurrent: () {},
    );
  }

  ExperimentalPagedManifest manifest(Uint8List head) {
    final auth = s.openHead(head);
    return s.openRoot(auth, store.objects[pagedHex(auth.objectId)]!);
  }

  test(
    'insertion splits a full512-leaf branch without needing65536documents',
    () async {
      final docs = await fixture.documents(640),
          incoming = docs[64],
          refs = <ExperimentalPagedReference>[];
      final groups = <List<ExperimentalCatalogDocument>>[
        [
          for (var i = 0; i < 129; i++)
            if (i != 64) docs[i],
        ],
        for (var i = 129; i < 640; i++) [docs[i]],
      ];
      for (final group in groups) {
        final page = s.sealRecords(
          objectId: fixture.nextId(),
          documents: group,
        );
        refs.add(page.reference);
        await store.installObject(
          page.reference.objectId,
          Stream.value(page.ciphertext),
        );
      }
      await fixture.installPayloads(store);
      final retained = fixture.keys[64];
      for (final key in fixture.keys)
        if (!identical(key, retained)) key.dispose();
      fixture.keys
        ..clear()
        ..add(retained);
      final head = await root([refs]),
          baseline = await proof(head),
          directory = await s.openReadDirectory(
            head: head,
            source: store,
            checkCurrent: () {},
          );
      try {
        expect(directory.pageCount, 512);
        final candidate = await s.mutateDirectory(
          directory: directory,
          baseline: baseline,
          documentId: incoming.documentId,
          allowInsert: true,
          change: (_) => incoming,
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
        fixture.releaseInputKeys();
        expect(candidate.objects, hasLength(5));
        await publish(candidate, head);
        expect(
          manifest(candidate.head).references
              .where((ref) => ref.kind == ExperimentalPagedObjectKind.branch),
          hasLength(2),
        );
        final next = await s.openReadDirectory(
          head: candidate.head,
          source: store,
          checkCurrent: () {},
        );
        try {
          expect(next.recordCount, 640);
          expect(next.pageCount, 513);
        } finally {
          next.close();
        }
      } finally {
        directory.close();
      }
    },
  );
  test(
    'removing an entire branch shares the other branch byte-for-byte',
    () async {
      final docs = await fixture.documents(2),
          refs = <ExperimentalPagedReference>[];
      for (final doc in docs) {
        final page = s.sealRecords(
          objectId: fixture.nextId(),
          documents: [doc],
        );
        refs.add(page.reference);
        await store.installObject(
          page.reference.objectId,
          Stream.value(page.ciphertext),
        );
      }
      await fixture.installPayloads(store);
      fixture.releaseInputKeys();
      final head = await root([
            [refs[0]],
            [refs[1]],
          ]),
          old = manifest(head),
          other = old.references.last,
          baseline = await proof(head),
          directory = await s.openReadDirectory(
            head: head,
            source: store,
            checkCurrent: () {},
          );
      final bytes = Uint8List.fromList(
        store.objects[pagedHex(other.objectId)]!,
      );
      try {
        final candidate = await s.mutateDirectory(
          directory: directory,
          baseline: baseline,
          documentId: pagedId(1000),
          change: (_) => null,
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
        expect(candidate.objects, hasLength(1));
        await publish(candidate, head);
        expect(
          manifest(candidate.head).references.single.objectId,
          other.objectId,
        );
        expect(store.objects[pagedHex(other.objectId)], bytes);
        expect((await proof(candidate.head)).recordCount, 1);
      } finally {
        directory.close();
      }
    },
  );
  test(
    'wide UTF8 names split on byte budget before record count limit',
    () async {
      final docs = await fixture.documents(129, wideNames: true),
          incoming = docs.first;
      final pages = s.packRecords(
        documents: docs.sublist(1),
        nextPageId: fixture.nextId,
      );
      expect(pages.first.reference.recordCount, lessThan(128));
      for (final page in pages)
        await store.installObject(
          page.reference.objectId,
          Stream.value(page.ciphertext),
        );
      await fixture.installPayloads(store);
      final retained = fixture.keys.first;
      for (final key in fixture.keys.skip(1)) key.dispose();
      fixture.keys
        ..clear()
        ..add(retained);
      final head = await root([pages.map((page) => page.reference).toList()]),
          baseline = await proof(head),
          directory = await s.openReadDirectory(
            head: head,
            source: store,
            checkCurrent: () {},
          );
      try {
        final candidate = await s.mutateDirectory(
          directory: directory,
          baseline: baseline,
          documentId: incoming.documentId,
          allowInsert: true,
          change: (_) => incoming,
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
        fixture.releaseInputKeys();
        expect(candidate.objects, hasLength(4));
        await publish(candidate, head);
        final next = await s.openReadDirectory(
          head: candidate.head,
          source: store,
          checkCurrent: () {},
        );
        try {
          expect(next.recordCount, 129);
          expect(next.pageCount, pages.length + 1);
        } finally {
          next.close();
        }
      } finally {
        directory.close();
      }
    },
  );
}
