import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';

import 'support/paged_snapshot_fixture.dart';

ExperimentalCatalogDocument renamed(
  ExperimentalCatalogDocument old,
  String name,
) => ExperimentalCatalogDocument(
  documentId: old.documentId,
  name: name,
  kind: old.kind,
  customTypeName: old.customTypeName,
  createdAtUtc: old.createdAtUtc,
  updatedAtUtc: old.updatedAtUtc,
  personIds: old.personIds,
  assets: old.assets,
);
void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late PagedMemoryStore store;
  final sessions = <ExperimentalPagedWalletSession>[];
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    fixture = PagedFixture(sodium);
    store = PagedMemoryStore();
  });
  tearDown(() {
    for (final s in sessions) s.close();
    sessions.clear();
    fixture.close();
  });
  ExperimentalPagedWalletSession session() {
    final s = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
    sessions.add(s);
    return s;
  }

  Future<Uint8List> seed(ExperimentalPagedWalletSession s, int count) async {
    final docs = await fixture.documents(count),
        c = s.buildSnapshot(
          documents: docs,
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
    await fixture.installPayloads(store);
    await fixture.install(store, c);
    fixture.releaseInputKeys();
    store.head = c.head;
    return c.head;
  }

  Future<ExperimentalVerifiedPagedTraversal> verify(
    ExperimentalPagedWalletSession s,
    Uint8List head,
    Uint8List? anchor,
  ) => s.verifyTraversal(
    head: head,
    publishedHead: anchor,
    source: store,
    checkCurrent: () {},
  );
  Future<ExperimentalPagedReadDirectory> open(
    ExperimentalPagedWalletSession s,
    Uint8List head,
  ) => s.openReadDirectory(head: head, source: store, checkCurrent: () {});
  Future<void> publish(
    ExperimentalPagedWalletSession s,
    ExperimentalPagedSnapshotCandidate candidate,
    Uint8List old,
  ) async {
    await fixture.install(store, candidate);
    final proof = await verify(s, candidate.head, old);
    await s.publishTraversal(
      proof,
      store: store,
      expectedHead: old,
      checkCurrent: () {},
    );
  }

  test('10000 record rename changes one leaf, branch and root with original bytes retained', () async {
    final s = session(),
        head = await seed(s, 10000),
        baseline = await verify(s, head, head),
        directory = await open(s, head);
    final original = {
      for (final e in store.objects.entries) e.key: Uint8List.fromList(e.value),
    };
    try {
      final candidate = await s.mutateDirectory(
        directory: directory,
        baseline: baseline,
        documentId: pagedId(1000),
        change: (old) => renamed(old!, 'Ten-year renamed'),
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      expect(candidate.objects, hasLength(3));
      await publish(s, candidate, head);
      final next = await open(s, candidate.head);
      try {
        expect(next.recordCount, 10000);
        expect(
          await next.withRecordPage(
            0,
            (page) async => page.documents.first.name,
          ),
          'Ten-year renamed',
        );
      } finally {
        next.close();
      }
      for (final e in original.entries) expect(store.objects[e.key], e.value);
    } finally {
      directory.close();
    }
  }, timeout: Timeout(Duration(minutes: 2)));
  for (final missing in [0, 64, 128])
    test(
      'insert record $missing into full leaf splits pages and preserves key budget',
      () async {
        final s = session(),
            docs = await fixture.documents(129),
            incoming = docs[missing];
        final c = s.buildSnapshot(
          documents: [
            for (var i = 0; i < docs.length; i++)
              if (i != missing) docs[i],
          ],
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
        await fixture.installPayloads(store);
        await fixture.install(store, c);
        store.head = c.head;
        final keep = fixture.keys[missing];
        for (final key in fixture.keys)
          if (!identical(key, keep)) key.dispose();
        fixture.keys
          ..clear()
          ..add(keep);
        final baseline = await verify(s, c.head, c.head),
            directory = await open(s, c.head);
        try {
          final candidate = await s.mutateDirectory(
            directory: directory,
            baseline: baseline,
            documentId: incoming.documentId,
            change: (old) {
              expect(old, isNull);
              return incoming;
            },
            allowInsert: true,
            updatedAtUtc: DateTime.utc(2026),
            nextObjectId: fixture.nextId,
          );
          fixture.releaseInputKeys();
          await publish(s, candidate, c.head);
          final next = await open(s, candidate.head);
          try {
            expect(next.recordCount, 129);
            expect(next.pageCount, 2);
          } finally {
            next.close();
          }
        } finally {
          directory.close();
        }
      },
    );
  test('deleting last record retains historical original and yields empty current snapshot', () async {
    final s = session(),
        head = await seed(s, 1),
        baseline = await verify(s, head, head),
        directory = await open(s, head);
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
      await publish(s, candidate, head);
      final proof = await verify(s, candidate.head, candidate.head);
      expect(proof.recordCount, 0);
      expect(proof.historySnapshots, 2);
      expect(
        proof.objects.where(
          (o) => o.kind == ExperimentalPagedClosureKind.payload,
        ),
        hasLength(1),
      );
    } finally {
      directory.close();
    }
  });
  test('metadata-only change uses no record replacement and preserves all originals', () async {
    final s = session(),
        head = await seed(s, 129),
        baseline = await verify(s, head, head),
        directory = await open(s, head);
    try {
      final candidate = await s.mutateDirectory(
        directory: directory,
        baseline: baseline,
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            officialName: 'Generated renamed profile',
          ),
        ),
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      expect(candidate.objects, hasLength(2));
      await publish(s, candidate, head);
      final next = await open(s, candidate.head);
      try {
        expect(
          (await next.readMetadata()).household!.profile.officialName,
          'Generated renamed profile',
        );
      } finally {
        next.close();
      }
    } finally {
      directory.close();
    }
  });
  test('unknown identity, retired allocation and throwing callback never change source', () async {
    final s = session(),
        head = await seed(s, 129),
        baseline = await verify(s, head, head),
        directory = await open(s, head);
    try {
      await expectLater(
        s.mutateDirectory(
          directory: directory,
          baseline: baseline,
          documentId: pagedId(90000),
          change: (_) => null,
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        ),
        throwsFormatException,
      );
      await expectLater(
        s.mutateDirectory(
          directory: directory,
          baseline: baseline,
          documentId: pagedId(1000),
          change: (old) => renamed(old!, 'No collision'),
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: () => pagedId(1000),
        ),
        throwsFormatException,
      );
      await expectLater(
        s.mutateDirectory(
          directory: directory,
          baseline: baseline,
          documentId: pagedId(1000),
          change: (_) => throw StateError('Generated callback'),
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        ),
        throwsStateError,
      );
      expect(store.head, head);
      expect(store.commits, 0);
      expect(
        await directory.withRecordPage(
          0,
          (page) async => page.documents.length,
        ),
        128,
      );
    } finally {
      directory.close();
    }
  });
  test(
    'fresh document identity is reserved before branch allocation',
    () async {
      final s = session(),
          head = await seed(s, 0),
          baseline = await verify(s, head, head),
          directory = await open(s, head);
      final incoming = (await fixture.documents(1)).single;
      var calls = 0;
      try {
        await expectLater(
          s.mutateDirectory(
            directory: directory,
            baseline: baseline,
            documentId: incoming.documentId,
            change: (_) => incoming,
            allowInsert: true,
            updatedAtUtc: DateTime.utc(2026),
            nextObjectId: () =>
                ++calls == 2 ? incoming.documentId : fixture.nextId(),
          ),
          throwsFormatException,
        );
        expect(calls, 2);
        expect(store.head, head);
        expect(store.commits, 0);
      } finally {
        directory.close();
      }
    },
  );
  test(
    'fresh replacement payload is reserved before branch allocation',
    () async {
      final s = session(),
          head = await seed(s, 1),
          baseline = await verify(s, head, head),
          directory = await open(s, head),
          key = sodium.secureRandom(32);
      var calls = 0;
      final payload = pagedId(90000);
      try {
        await expectLater(
          s.mutateDirectory(
            directory: directory,
            baseline: baseline,
            documentId: pagedId(1000),
            change: (old) => ExperimentalCatalogDocument(
              documentId: old!.documentId,
              name: old.name,
              kind: old.kind,
              customTypeName: old.customTypeName,
              createdAtUtc: old.createdAtUtc,
              updatedAtUtc: old.updatedAtUtc,
              personIds: old.personIds,
              assets: [
                ExperimentalCatalogAsset(
                  payloadId: payload,
                  ciphertextBytes: old.assets.single.ciphertextBytes,
                  digest: old.assets.single.digest,
                  contentKey: key,
                ),
              ],
            ),
            updatedAtUtc: DateTime.utc(2026),
            nextObjectId: () => ++calls == 2 ? payload : fixture.nextId(),
          ),
          throwsFormatException,
        );
        expect(calls, 2);
        expect(store.head, head);
      } finally {
        key.dispose();
        directory.close();
      }
    },
  );
  test(
    'fresh recovery envelope is reserved before metadata allocation',
    () async {
      final s = session(),
          head = await seed(s, 0),
          baseline = await verify(s, head, head),
          directory = await open(s, head),
          key = sodium.secureRandom(32),
          id = pagedId(90000);
      try {
        final envelope = ExperimentalRecoveryEnvelope.wrap(
          sodium: sodium,
          recoveryKey: key,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          envelopeId: id,
        );
        final registry = ExperimentalRecoveryRegistry(
          vaultId: pagedId(1),
          registrations: [
            ExperimentalRecoveryRegistration.create(
              sodium: sodium,
              vaultId: pagedId(1),
              envelopeId: id,
              recoveryEnvelope: envelope,
              createdAtUtc: DateTime.utc(2026),
            ),
          ],
        );
        await expectLater(
          s.mutateDirectory(
            directory: directory,
            baseline: baseline,
            recovery: registry,
            updatedAtUtc: DateTime.utc(2026),
            nextObjectId: () => id,
          ),
          throwsFormatException,
        );
        expect(store.head, head);
        expect(store.commits, 0);
      } finally {
        key.dispose();
        directory.close();
      }
    },
  );
}
