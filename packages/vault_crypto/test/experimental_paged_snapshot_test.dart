import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_paged_manifest_cipher.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'support/paged_snapshot_fixture.dart';

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late PagedMemoryStore store;
  final sessions = <ExperimentalPagedWalletSession>[];
  setUpAll(() async => sodium = await SodiumSumoInit.init());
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
    final s = fixture.session();
    sessions.add(s);
    return s;
  }

  Future<ExperimentalOpenedPagedSnapshot> initial(
    ExperimentalPagedWalletSession s, {
    int count = 3,
    bool wideNames = false,
  }) async {
    final docs = await fixture.documents(count, wideNames: wideNames);
    await fixture.installPayloads(store);
    final candidate = s.buildSnapshot(
      documents: docs,
      createdAtUtc: DateTime.utc(2026, 11, 17),
      nextObjectId: fixture.nextId,
    );
    await fixture.install(store, candidate);
    return s.openSnapshot(head: candidate.head, source: store);
  }

  test('129 actual encrypted files publish, fresh reopen, path-copy rename and retain history', () async {
    var s = session();
    var opened = await initial(s, count: 129, wideNames: true);
    final proof = await s.verifySnapshot(opened);
    expect(proof.historySnapshots, 1);
    expect(opened.documents, hasLength(129));
    expect(
      proof.objects
          .where((o) => o.kind == ExperimentalPagedClosureKind.records)
          .fold<int>(0, (n, o) => n + o.ciphertextBytes),
      greaterThan(65536),
    );
    expect(
      proof.objects.where(
        (o) => o.kind == ExperimentalPagedClosureKind.records,
      ),
      hasLength(2),
    );
    await s.publishSnapshot(
      proof,
      store: store,
      expectedHead: null,
      checkCurrent: () {},
    );
    final oldHead = Uint8List.fromList(store.head!);
    final original = {
      for (final e in store.objects.entries) e.key: Uint8List.fromList(e.value),
    };
    opened.close();
    s.close();
    fixture.releaseInputKeys();
    s = session();
    opened = await s.openSnapshot(head: store.head!, source: store);
    final edit = s.renameDocument(
      snapshot: opened,
      documentId: pagedId(1000),
      name: 'Renamed generated',
      updatedAtUtc: DateTime.utc(2019),
      nextObjectId: fixture.nextId,
    );
    expect(edit.objects, hasLength(3)); // One leaf, one branch, one root.
    await fixture.install(store, edit);
    final next = await s.openSnapshot(head: edit.head, source: store);
    expect(next.documents.first.name, 'Renamed generated');
    expect(next.documents.first.updatedAtUtc, DateTime.utc(2026, 11, 17));
    final verified = await s.verifySnapshot(next);
    expect(verified.historySnapshots, 2);
    await s.publishSnapshot(
      verified,
      store: store,
      expectedHead: oldHead,
      checkCurrent: () {},
    );
    for (final entry in original.entries)
      expect(store.objects[entry.key], entry.value);
    final leaves = verified.objects.where(
      (o) => o.kind == ExperimentalPagedClosureKind.records,
    );
    expect(
      leaves,
      hasLength(3),
    ); // unchanged second leaf shared across both snapshots.
    next.close();
    opened.close();
    s.close();
    final fresh = session();
    final reopened = await fresh.openSnapshot(head: store.head!, source: store);
    expect(reopened.documents.first.name, 'Renamed generated');
    expect((await fresh.verifySnapshot(reopened)).historySnapshots, 2);
    reopened.close();
  });
  test('payload alteration cannot authorize publication', () async {
    final owner = session();
    final opened = await initial(owner);
    final id = store.objects.keys.first;
    store.objects[id]![10] ^= 1;
    await expectLater(owner.verifySnapshot(opened), throwsA(isA<Exception>()));
    expect(store.commits, 0);
    opened.close();
  });
  test('missing record page rejects snapshot opening', () async {
    final s = session(), opened = await initial(s);
    final proof = await s.verifySnapshot(opened);
    final leaf = proof.objects.singleWhere(
      (o) => o.kind == ExperimentalPagedClosureKind.records,
    );
    store.objects.remove(pagedHex(leaf.objectId));
    await expectLater(
      s.openSnapshot(head: opened.head, source: store),
      throwsStateError,
    );
    opened.close();
  });
  test(
    'authenticated page digest rejects tampered ciphertext on reopen',
    () async {
      final s = session(), opened = await initial(s);
      final proof = await s.verifySnapshot(opened);
      final leaf = proof.objects.singleWhere(
        (o) => o.kind == ExperimentalPagedClosureKind.records,
      );
      store.objects[pagedHex(leaf.objectId)]![80] ^= 1;
      await expectLater(
        s.openSnapshot(head: opened.head, source: store),
        throwsFormatException,
      );
      opened.close();
    },
  );
  test('stale head and foreign or closed proof never commit', () async {
    final s = session(), opened = await initial(s), other = session();
    final proof = await s.verifySnapshot(opened);
    expect(() => other.headForCommit(proof), throwsStateError);
    store.head = Uint8List(ExperimentalPagedManifestCipher.headBytes);
    await expectLater(
      s.publishSnapshot(
        proof,
        store: store,
        expectedHead: null,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    expect(store.commits, 0);
    opened.close();
    expect(() => s.headForCommit(proof), throwsStateError);
  });
  test('proof cannot publish into a different empty store', () async {
    final s = session(), opened = await initial(s);
    final proof = await s.verifySnapshot(opened);
    final other = PagedMemoryStore();
    await expectLater(
      s.publishSnapshot(
        proof,
        store: other,
        expectedHead: null,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    expect(other.commits, 0);
    expect(other.head, isNull);
    opened.close();
  });
  test(
    'snapshot close during precommit read revokes proof before CAS',
    () async {
      final s = session(), opened = await initial(s);
      final proof = await s.verifySnapshot(opened);
      store.beforeReadHead = opened.close;
      await expectLater(
        s.publishSnapshot(
          proof,
          store: store,
          expectedHead: null,
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      expect(store.commits, 0);
    },
  );
  test(
    'post-commit failure is uncertain and preserves objects for reconciliation',
    () async {
      final s = session(), opened = await initial(s);
      final proof = await s.verifySnapshot(opened);
      final count = store.objects.length;
      store.failAfterCommit = true;
      await expectLater(
        s.publishSnapshot(
          proof,
          store: store,
          expectedHead: null,
          checkCurrent: () {},
        ),
        throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
      );
      expect(store.head, opened.head);
      expect(store.objects, hasLength(count));
      opened.close();
      final fresh = session();
      final recovered = await fresh.openSnapshot(
        head: store.head!,
        source: store,
      );
      await fresh.verifySnapshot(recovered);
      recovered.close();
    },
  );
  test('liveness revocation during precommit read never commits', () async {
    final s = session(), opened = await initial(s);
    final proof = await s.verifySnapshot(opened);
    store.beforeReadHead = s.close;
    await expectLater(
      s.publishSnapshot(
        proof,
        store: store,
        expectedHead: null,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    expect(store.commits, 0);
  });
  test('expected head copied before asynchronous work', () async {
    final s = session(), opened = await initial(s);
    var proof = await s.verifySnapshot(opened);
    await s.publishSnapshot(
      proof,
      store: store,
      expectedHead: null,
      checkCurrent: () {},
    );
    final expected = Uint8List.fromList(store.head!);
    final edit = s.renameDocument(
      snapshot: opened,
      documentId: pagedId(1000),
      name: 'New generated',
      updatedAtUtc: DateTime.utc(2026, 11, 18),
      nextObjectId: fixture.nextId,
    );
    await fixture.install(store, edit);
    final next = await s.openSnapshot(head: edit.head, source: store);
    proof = await s.verifySnapshot(next);
    store.beforeReadHead = () => expected.fillRange(0, expected.length, 0);
    await s.publishSnapshot(
      proof,
      store: store,
      expectedHead: expected,
      checkCurrent: () {},
    );
    expect(store.head, edit.head);
    next.close();
    opened.close();
  });
  test(
    'retained missing ancestor and bounded history refuse full proof',
    () async {
      final s = session(), opened = await initial(s);
      final edit = s.renameDocument(
        snapshot: opened,
        documentId: pagedId(1000),
        name: 'Changed generated',
        updatedAtUtc: DateTime.utc(2026, 11, 18),
        nextObjectId: fixture.nextId,
      );
      await fixture.install(store, edit);
      final next = await s.openSnapshot(head: edit.head, source: store);
      await expectLater(
        s.verifySnapshot(next, historyLimit: 1),
        throwsFormatException,
      );
      final oldRoot = s.openHead(opened.head).objectId;
      store.objects.remove(pagedHex(oldRoot));
      await expectLater(s.verifySnapshot(next), throwsStateError);
      next.close();
      opened.close();
    },
  );
  test(
    'generated object IDs cannot collide with document identities',
    () async {
      final s = session(), docs = await fixture.documents(1);
      expect(
        () => s.buildSnapshot(
          documents: docs,
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: () => docs.first.documentId,
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'whole snapshot validates household, trip links and exact recovery objects',
    () async {
      final s = session(), docs = await fixture.documents(2);
      final household = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Generated Person'),
        members: [
          ExperimentalFamilyMember(
            id: 'generated-family',
            name: 'Generated Family',
          ),
        ],
      );
      final trips = ExperimentalPrivateTrips([
        ExperimentalPrivateTrip(
          id: pagedHex(pagedId(400)),
          name: 'Generated trip',
          createdAtUtc: DateTime.utc(2026),
          updatedAtUtc: DateTime.utc(2026),
          travelerIds: {'self', 'generated-family'},
          documentIds: {pagedHex(docs.first.documentId)},
        ),
      ]);
      final recoveryKey = sodium.secureRandom(32);
      try {
        final envelopeId = pagedId(500),
            envelope = ExperimentalRecoveryEnvelope.wrap(
              sodium: sodium,
              recoveryKey: recoveryKey,
              rootKey: fixture.root,
              vaultId: pagedId(1),
              envelopeId: pagedId(500),
            );
        final registry = ExperimentalRecoveryRegistry(
          vaultId: pagedId(1),
          registrations: [
            ExperimentalRecoveryRegistration.create(
              sodium: sodium,
              vaultId: pagedId(1),
              envelopeId: envelopeId,
              recoveryEnvelope: envelope,
              createdAtUtc: DateTime.utc(2026),
            ),
          ],
        );
        await fixture.installPayloads(store);
        await store.installObject(envelopeId, Stream.value(envelope));
        final candidate = s.buildSnapshot(
          documents: docs,
          household: household,
          trips: trips,
          recovery: registry,
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
        await fixture.install(store, candidate);
        final opened = await s.openSnapshot(
          head: candidate.head,
          source: store,
        );
        expect(opened.household!.members.single.name, 'Generated Family');
        expect(opened.trips!.trips.single.documentIds, {
          pagedHex(docs.first.documentId),
        });
        final proof = await s.verifySnapshot(opened);
        expect(
          proof.objects.where(
            (o) => o.kind == ExperimentalPagedClosureKind.envelope,
          ),
          hasLength(1),
        );
        final dropped = s.buildSnapshot(
          documents: docs,
          household: household,
          trips: trips,
          parentHead: opened.head,
          createdAtUtc: DateTime.utc(2026, 11, 18),
          nextObjectId: fixture.nextId,
        );
        await fixture.install(store, dropped);
        final child = await s.openSnapshot(head: dropped.head, source: store);
        await expectLater(s.verifySnapshot(child), throwsFormatException);
        child.close();
        store.objects[pagedHex(envelopeId)]![80] ^= 1;
        await expectLater(
          s.openSnapshot(head: candidate.head, source: store),
          throwsFormatException,
        );
        opened.close();
        final dangling = ExperimentalPrivateTrips([
          ExperimentalPrivateTrip(
            id: pagedHex(pagedId(401)),
            name: 'Invalid generated link',
            createdAtUtc: DateTime.utc(2026),
            updatedAtUtc: DateTime.utc(2026),
            documentIds: {pagedHex(pagedId(999))},
          ),
        ]);
        expect(
          () => s.buildSnapshot(
            documents: docs,
            household: household,
            trips: dangling,
            createdAtUtc: DateTime.utc(2026),
            nextObjectId: fixture.nextId,
          ),
          throwsFormatException,
        );
      } finally {
        recoveryKey.dispose();
      }
    },
  );
  test('empty wallet produces an authenticated complete closure', () async {
    final s = session(),
        candidate = s.buildSnapshot(
          documents: [],
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
    await fixture.install(store, candidate);
    final opened = await s.openSnapshot(head: candidate.head, source: store);
    final proof = await s.verifySnapshot(opened);
    expect(proof.objects, hasLength(1));
    expect(opened.documents, isEmpty);
    opened.close();
  });
}
