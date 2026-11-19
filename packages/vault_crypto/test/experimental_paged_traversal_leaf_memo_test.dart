import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_crypto/experimental_paged_manifest.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_paged_records_test.dart' show CopyFaultSodium;
import 'support/paged_snapshot_fixture.dart';

final class LeafSource implements ExperimentalCiphertextSource {
  LeafSource(this.store);
  final PagedMemoryStore store;
  final reads = <String, int>{};
  void Function(Uint8List)? beforeRead;
  @override
  void Function()? onRevoked;
  @override
  Future<Uint8List?> readHead() => store.readHead();
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    final key = pagedHex(id);
    reads[key] = (reads[key] ?? 0) + 1;
    beforeRead?.call(id);
    yield* store.readObject(id);
  }
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late PagedMemoryStore store;
  late LeafSource source;
  late ExperimentalPagedWalletSession keys;
  final extraSessions = <ExperimentalPagedWalletSession>[];
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    fixture = PagedFixture(sodium);
    store = PagedMemoryStore();
    source = LeafSource(store);
    keys = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
  });
  tearDown(() {
    for (final session in extraSessions) session.close();
    extraSessions.clear();
    keys.close();
    fixture.close();
  });
  Future<void> install(ExperimentalSealedPagedPage page) => store.installObject(
    page.reference.objectId,
    Stream.value(page.ciphertext),
  );
  Future<List<ExperimentalPagedReference>> leaves(int count) async {
    final docs = await fixture.documents(count),
        result = <ExperimentalPagedReference>[];
    await fixture.installPayloads(store);
    for (final doc in docs) {
      final leaf = keys.sealRecords(
        objectId: fixture.nextId(),
        documents: [doc],
      );
      await install(leaf);
      result.add(leaf.reference);
    }
    return result;
  }

  Future<ExperimentalPagedReference> branch(
    List<ExperimentalPagedReference> refs,
  ) async {
    final id = fixture.nextId(),
        count = refs.fold<int>(0, (sum, ref) => sum + ref.recordCount);
    final sealed = keys.sealManifest(
      id,
      ExperimentalPagedManifest.branch(recordCount: count, references: refs),
    );
    final result = ExperimentalPagedReference(
      kind: ExperimentalPagedObjectKind.branch,
      objectId: id,
      ciphertextBytes: sealed.ciphertext.length,
      digest: sealed.digest,
      recordCount: count,
      firstRecordId: refs.first.firstRecordId,
      lastRecordId: refs.last.lastRecordId,
    );
    await store.installObject(id, Stream.value(sealed.ciphertext));
    return result;
  }

  Future<Uint8List> root(
    List<ExperimentalPagedReference> refs, {
    Uint8List? parent,
    List<ExperimentalPagedReference> metadata = const [],
  }) async {
    final recordCount = refs.fold<int>(0, (sum, ref) => sum + ref.recordCount);
    final sealed = keys.sealManifest(
      fixture.nextId(),
      ExperimentalPagedManifest.root(
        snapshotId: fixture.nextId(),
        createdAtUtc: DateTime.utc(2026),
        recordCount: recordCount,
        references: [...refs, ...metadata],
        parentHead: parent,
      ),
    );
    final head = keys.sealHead(sealed), authenticated = keys.openHead(head);
    await store.installObject(
      authenticated.objectId,
      Stream.value(sealed.ciphertext),
    );
    return head;
  }

  Future<List<Uint8List>> repeated(
    List<ExperimentalPagedReference> refs,
    int count,
  ) async {
    final shared = await branch(refs), heads = <Uint8List>[];
    for (var i = 0; i < count; i++) {
      heads.add(
        await root([shared], parent: heads.isEmpty ? null : heads.last),
      );
    }
    fixture.releaseInputKeys();
    store.head = heads.last;
    return heads;
  }

  Future<ExperimentalVerifiedPagedTraversal> verify({
    int bytes = 8 * 1024 * 1024,
    int pages = 256,
    void Function()? check,
    ExperimentalPagedWalletSession? session,
  }) => (session ?? keys).verifyTraversal(
    head: store.head!,
    publishedHead: store.head,
    source: source,
    checkCurrent: check ?? () {},
    leafMemoByteLimit: bytes,
    leafMemoPageLimit: pages,
  );
  Map<String, Object> facts(ExperimentalVerifiedPagedTraversal proof) => {
    'head': pagedHex(proof.head),
    'parent': proof.parentHead == null ? '' : pagedHex(proof.parentHead!),
    'records': proof.recordCount,
    'history': proof.historySnapshots,
    'roles': proof.identityRoles,
    'objects': {
      for (final object in proof.objects)
        pagedHex(object.objectId): [
          object.kind,
          object.ciphertextBytes,
          pagedHex(object.digest),
        ],
    },
  };

  test('resident shared leaves read once; disabled oracle and fresh traversal agree', () async {
    final refs = await leaves(3);
    await repeated(refs, 5);
    final baseline = await verify(bytes: 0);
    for (final ref in refs) expect(source.reads[pagedHex(ref.objectId)], 5);
    source.reads.clear();
    final cached = await verify();
    for (final ref in refs) expect(source.reads[pagedHex(ref.objectId)], 1);
    expect(facts(cached), facts(baseline));
    source.reads.clear();
    await verify();
    for (final ref in refs) expect(source.reads[pagedHex(ref.objectId)], 1);
  });
  test(
    'page and byte eviction safely fall back to full leaf verification',
    () async {
      final refs = await leaves(3);
      await repeated(refs, 4);
      final baseline = facts(await verify(bytes: 0));
      for (final limits in [
        (1, 1024 * 1024),
        (256, 1),
        (256, 1200),
        (0, 1024 * 1024),
      ]) {
        source.reads.clear();
        expect(
          facts(await verify(pages: limits.$1, bytes: limits.$2)),
          baseline,
        );
        for (final ref in refs) expect(source.reads[pagedHex(ref.objectId)], 4);
      }
    },
  );
  test(
    'different immutable versions read separately while shared siblings hit',
    () async {
      final refs = await leaves(2);
      final older = await root([await branch(refs)]);
      // Same first document and real key, but a new encrypted leaf identity/version.
      final opened = keys.openRecords(
        reference: refs.first,
        ciphertext: store.objects[pagedHex(refs.first.objectId)]!,
      );
      late ExperimentalSealedPagedPage replacement;
      try {
        replacement = keys.sealRecords(
          objectId: fixture.nextId(),
          documents: opened.documents,
        );
      } finally {
        opened.close();
      }
      await install(replacement);
      store.head = await root([
        await branch([replacement.reference, refs.last]),
      ], parent: older);
      fixture.releaseInputKeys();
      source.reads.clear();
      await verify();
      expect(source.reads[pagedHex(refs.first.objectId)], 1);
      expect(source.reads[pagedHex(replacement.reference.objectId)], 1);
      expect(source.reads[pagedHex(refs.last.objectId)], 1);
    },
  );
  for (final mode in ['owner', 'trip', 'reminder']) {
    test('cached leaf rechecks older snapshot $mode references', () async {
      final docs = await fixture.documents(1), good = docs.single;
      final document = ExperimentalCatalogDocument(
        documentId: good.documentId,
        name: good.name,
        kind: good.kind,
        customTypeName: good.customTypeName,
        createdAtUtc: good.createdAtUtc,
        updatedAtUtc: good.updatedAtUtc,
        personIds: mode == 'owner' ? {'family'} : good.personIds,
        assets: good.assets,
      );
      await fixture.installPayloads(store);
      final leaf = keys.sealRecords(
        objectId: fixture.nextId(),
        documents: [document],
      );
      await install(leaf);
      final shared = await branch([leaf.reference]);
      final validHousehold = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Generated'),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Generated Family'),
        ],
      );
      final badHousehold = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(
          officialName: 'Generated',
          preferences: mode == 'reminder'
              ? ExperimentalUserPreferences(
                  expiryReminders: [
                    DocumentExpiryReminder(
                      documentId: pagedHex(pagedId(9999)),
                      sourceAssetIds: {pagedHex(pagedId(100000))},
                      expiresOn: ReminderDay(2027, 1, 1),
                    ),
                  ],
                )
              : null,
        ),
      );
      final olderHousehold = keys.sealHousehold(fixture.nextId(), badHousehold);
      await install(olderHousehold);
      final metadata = [olderHousehold.reference];
      if (mode == 'trip') {
        final trips = keys.sealTrips(
          fixture.nextId(),
          ExperimentalPrivateTrips([
            ExperimentalPrivateTrip(
              id: pagedHex(pagedId(9000)),
              name: 'Generated',
              createdAtUtc: DateTime.utc(2026),
              updatedAtUtc: DateTime.utc(2026),
              documentIds: {pagedHex(pagedId(9999))},
            ),
          ]),
        );
        await install(trips);
        metadata.add(trips.reference);
      }
      final older = await root([shared], metadata: metadata);
      final newerHousehold = keys.sealHousehold(
        fixture.nextId(),
        validHousehold,
      );
      await install(newerHousehold);
      store.head = await root(
        [shared],
        parent: older,
        metadata: [newerHousehold.reference],
      );
      fixture.releaseInputKeys();
      for (final budget in [0, 8 * 1024 * 1024]) {
        source.reads.clear();
        await expectLater(verify(bytes: budget), throwsA(anything));
        expect(
          source.reads[pagedHex(leaf.reference.objectId)],
          budget == 0 ? 2 : 1,
        );
      }
    });
  }
  for (final fault in [
    'old-leaf-missing',
    'old-leaf-corrupt',
    'old-payload-corrupt',
  ]) {
    test('first-seen historical $fault cannot be memoized', () async {
      final refs = await leaves(2);
      final older = await root([await branch(refs)]);
      store.head = await root([
        await branch([refs.first]),
      ], parent: older);
      fixture.releaseInputKeys();
      final victim = fault == 'old-payload-corrupt'
          ? pagedHex(pagedId(100001))
          : pagedHex(refs.last.objectId);
      if (fault == 'old-leaf-missing') {
        store.objects.remove(victim);
      } else {
        store.objects[victim]![30] ^= 1;
      }
      for (final budget in [0, 8 * 1024 * 1024])
        await expectLater(verify(bytes: budget), throwsA(anything));
    });
  }
  test('conflicting same leaf descriptor refuses instead of hitting', () async {
    final refs = await leaves(2);
    final bad = ExperimentalPagedReference(
      kind: refs.first.kind,
      objectId: refs.first.objectId,
      ciphertextBytes: refs.first.ciphertextBytes,
      digest: refs.first.digest,
      recordCount: 1,
      firstRecordId: pagedId(999),
      lastRecordId: pagedId(999),
    );
    final older = await root([
      await branch([bad, refs.last]),
    ]);
    store.head = await root([await branch(refs)], parent: older);
    fixture.releaseInputKeys();
    for (final budget in [0, 8 * 1024 * 1024])
      await expectLater(verify(bytes: budget), throwsA(anything));
  });
  test(
    'cached sibling replay still rejects a cross-leaf duplicate payload',
    () async {
      final docs = await fixture.documents(1), good = docs.single;
      await fixture.installPayloads(store);
      final first = keys.sealRecords(
        objectId: fixture.nextId(),
        documents: [good],
      );
      final duplicate = ExperimentalCatalogDocument(
        documentId: pagedId(1001),
        name: good.name,
        kind: good.kind,
        customTypeName: good.customTypeName,
        createdAtUtc: good.createdAtUtc,
        updatedAtUtc: good.updatedAtUtc,
        personIds: good.personIds,
        assets: good.assets,
      );
      final second = keys.sealRecords(
        objectId: fixture.nextId(),
        documents: [duplicate],
      );
      await install(first);
      await install(second);
      final older = await root([
        await branch([first.reference, second.reference]),
      ]);
      store.head = await root([
        await branch([first.reference]),
      ], parent: older);
      fixture.releaseInputKeys();
      for (final budget in [0, 8 * 1024 * 1024]) {
        source.reads.clear();
        await expectLater(verify(bytes: budget), throwsFormatException);
        expect(
          source.reads[pagedHex(first.reference.objectId)],
          budget == 0 ? 2 : 1,
        );
        expect(source.reads[pagedHex(pagedId(100000))], 1);
      }
    },
  );
  test(
    'snapshot reserved metadata IDs still collide with a cached document',
    () async {
      final refs = await leaves(1), shared = await branch(refs);
      final household = keys.sealHousehold(
        pagedId(1000),
        ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(officialName: 'Generated'),
        ),
      );
      await install(household);
      final older = await root([shared], metadata: [household.reference]);
      store.head = await root([shared], parent: older);
      fixture.releaseInputKeys();
      for (final budget in [0, 8 * 1024 * 1024])
        await expectLater(verify(bytes: budget), throwsFormatException);
    },
  );
  test(
    'cancellation in cached-leaf phase preserves full liveness checks',
    () async {
      final refs = await leaves(1), shared = await branch(refs);
      final older = await root([shared]);
      store.head = await root([shared], parent: older);
      fixture.releaseInputKeys();
      var phase = false, checks = 0;
      final oldestRoot = pagedHex(keys.openHead(older).objectId);
      source.beforeRead = (id) {
        if (pagedHex(id) == oldestRoot) phase = true;
      };
      await verify(
        check: () {
          if (phase) checks++;
        },
      );
      final total = checks;
      expect(total, greaterThan(5));
      phase = false;
      checks = 0;
      source.reads.clear();
      await expectLater(
        verify(
          check: () {
            // Cancel after the older snapshot's root/directory IO and during its final
            // synchronous cached-leaf/liveness checks, before the final source pin.
            if (phase && ++checks == total - 3)
              throw StateError('Generated cached phase cancellation');
          },
        ),
        throwsStateError,
      );
      expect(source.reads[pagedHex(refs.single.objectId)], 1);
      source.beforeRead = null;
    },
  );
  test('cancel during a cached occurrence and final source divergence return no proof', () async {
    final refs = await leaves(2), heads = await repeated(refs, 3);
    var active = true;
    source.beforeRead = (id) {
      // The oldest root is reached after two snapshots have verified/reused leaves.
      if (pagedHex(id) == pagedHex(keys.openHead(heads.first).objectId))
        active = false;
    };
    await expectLater(
      verify(
        check: () {
          if (!active) throw StateError('Generated cancel');
        },
      ),
      throwsStateError,
    );
    source.beforeRead = null;
    active = true;
    var finalChecks = 0;
    store.beforeReadHead = () {
      finalChecks++;
    };
    // Count the unchanged run, then move the head at exactly its final read.
    await verify();
    final count = finalChecks;
    finalChecks = 0;
    store.beforeReadHead = () {
      if (++finalChecks == count) store.head![128] ^= 1;
    };
    await expectLater(verify(), throwsStateError);
    store.beforeReadHead = null;
  });
  test(
    'failed page key close grants no cache authority to a later traversal',
    () async {
      final refs = await leaves(1);
      await repeated(refs, 3);
      final faulty = CopyFaultSodium(sodium),
          session = ExperimentalPagedWalletSession.open(
            sodium: faulty,
            rootKey: fixture.root,
            vaultId: pagedId(1),
          );
      extraSessions.add(session);
      faulty.failClose = true;
      await expectLater(verify(session: session), throwsA(anything));
      expect(source.reads[pagedHex(refs.single.objectId)], 1);
      for (final key in faulty.keys) key.failClose = false;
      session.close();
      source.reads.clear();
      await verify();
      expect(source.reads[pagedHex(refs.single.objectId)], 1);
    },
  );
  test('memo bounds reject negative and excessive budgets before IO', () async {
    final refs = await leaves(1);
    await repeated(refs, 1);
    for (final limits in [
      (-1, 1),
      (64 * 1024 * 1024 + 1, 1),
      (1, -1),
      (1, 1025),
    ]) {
      source.reads.clear();
      await expectLater(
        verify(bytes: limits.$1, pages: limits.$2),
        throwsArgumentError,
      );
      expect(source.reads, isEmpty);
    }
  });
}
