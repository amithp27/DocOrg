import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/paged_snapshot_fixture.dart';

final class ReadStore implements ExperimentalSyntheticCiphertextStore {
  ReadStore(this.inner);
  final PagedMemoryStore inner;
  final readIds = <String>[];
  int commits = 0;
  Future<void> Function()? beforeRead;
  void Function()? beforeHead;
  void Function()? beforeCommit;
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? callback) => inner.onRevoked = callback;
  @override
  String get fixtureId => 'generated-repository-read';
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    readIds.add(pagedHex(id));
    await beforeRead?.call();
    yield* inner.readObject(id);
  }

  @override
  Future<Uint8List?> readHead() async {
    beforeHead?.call();
    return inner.readHead();
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      inner.installObject(id, bytes);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    commits++;
    beforeCommit?.call();
    await inner.commitHead(expected, next);
  }

  @override
  Future<void> cancel() => inner.cancel();
  @override
  Future<void> close() => inner.close();
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late ReadStore store;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    fixture = PagedFixture(sodium);
    store = ReadStore(PagedMemoryStore());
  });
  tearDown(() => fixture.close());
  Future<void> prepare({bool paged = true, int count = 129}) async {
    final docs = await fixture.documents(count);
    await fixture.installPayloads(store);
    final household = ExperimentalPrivateHousehold(
      profile: ExperimentalPrivateProfile(
        officialName: 'Generated Owner',
        languageTag: 'hi',
      ),
    );
    if (paged) {
      final session = fixture.session();
      try {
        final candidate = session.buildSnapshot(
          documents: docs,
          household: household,
          createdAtUtc: DateTime.utc(2026, 11, 18),
          nextObjectId: fixture.nextId,
        );
        await fixture.install(store, candidate);
        store.inner.head = candidate.head;
      } finally {
        session.close();
      }
    } else {
      final session = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
      );
      try {
        final candidate = session.seal(
          snapshotId: pagedId(8000),
          catalogId: pagedId(9000),
          documents: docs,
          household: household,
        );
        await store.installObject(
          pagedId(9000),
          Stream.value(candidate.catalog),
        );
        store.inner.head = candidate.head;
      } finally {
        session.close();
      }
    }
    fixture.releaseInputKeys();
  }

  Future<ExperimentalDocumentList> read({
    String query = '',
    String? person,
    bool newest = true,
    void Function(void Function()?)? register,
  }) => readExperimentalWalletDocuments(
    sodium: sodium,
    rootKey: fixture.root,
    vaultId: pagedId(1),
    store: store,
    registerKeyRevocation: register ?? (_) {},
    query: query,
    personId: person,
    newestFirst: newest,
  );
  test('existing enrolled listing API reads129paged documents without original decryption', () async {
    await prepare();
    final head = Uint8List.fromList(store.inner.head!);
    final listing = await read();
    expect(listing.documents, hasLength(129));
    expect(listing.documents.first.name, 'Generated 128');
    expect(listing.household!.profile.languageTag, 'hi');
    expect(listing.head, head);
    expect(store.readIds.any(fixture.payloads.containsKey), isFalse);
    expect(store.commits, 0);
    expect(store.inner.head, head);
    final matches = await read(query: 'Generated 12');
    expect(matches.documents, hasLength(10));
    final family = await read(
      query: 'generated owner',
      person: 'self',
      newest: false,
    );
    expect(family.documents, hasLength(129));
    expect(family.documents.first.name, 'Generated 0');
    // Old timestamps survive projection: these generated files predate the
    // current test date by more than five years. This is correctness, not a
    // five-year usage simulation or latency/capacity claim.
    expect(family.documents.first.createdAtUtc, DateTime.utc(2020));
  });
  test(
    'legacy listing retains the same DTO, family search and stable sorting',
    () async {
      await prepare(paged: false, count: 3);
      final listing = await read(query: 'generated owner', newest: false);
      expect(listing.documents, hasLength(3));
      expect(listing.documents.first.name, 'Generated 0');
      expect(listing.household!.profile.officialName, 'Generated Owner');
      expect(store.commits, 0);
    },
  );
  test('unknown family member and corrupted page refuse without changing stored bytes', () async {
    await prepare();
    final head = Uint8List.fromList(store.inner.head!);
    await expectLater(read(person: 'missing'), throwsStateError);
    final page = store.inner.objects.entries.firstWhere(
      (e) => !fixture.payloads.containsKey(e.key),
    );
    page.value[80] ^= 1;
    await expectLater(read(), throwsA(isA<Exception>()));
    expect(store.inner.head, head);
    expect(store.commits, 0);
  });
  test(
    'future head version is a preservation refusal, never a reset',
    () async {
      await prepare();
      store.inner.head![4] = 99;
      final before = Uint8List.fromList(store.inner.head!);
      await expectLater(
        read(),
        throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
      );
      expect(store.inner.head, before);
      expect(store.commits, 0);
    },
  );
  test('closing during asynchronous paged read revokes result and unregisters callbacks', () async {
    await prepare();
    final entered = Completer<void>(), release = Completer<void>();
    void Function()? revoke;
    store.beforeRead = () async {
      if (!entered.isCompleted) {
        entered.complete();
        await release.future;
      }
    };
    final outcome = expectLater(
      read(register: (value) => revoke = value),
      throwsStateError,
    );
    try {
      await entered.future.timeout(const Duration(seconds: 5));
      revoke!();
    } finally {
      release.complete();
      await outcome;
    }
    expect(revoke, isNull);
    expect(store.onRevoked, isNull);
    expect(store.commits, 0);
    expect(fixture.root.runUnlockedSync((bytes) => bytes.length), 32);
  });
  test('paged profile, owner/name edit, trip links and deletion use existing CRUD API', () async {
    await prepare();
    var listing = await read();
    final household = listing.household!.add(
      ExperimentalFamilyMember(id: 'family', name: 'Generated Family'),
    );
    final beforeProfile = store.inner.objects.length;
    await updateExperimentalPrivateHousehold(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      household: household,
      registerKeyRevocation: (_) {},
    );
    expect(store.inner.objects.length - beforeProfile, 2);
    listing = await read();
    final preserved = {
          for (final e in store.inner.objects.entries)
            e.key: Uint8List.fromList(e.value),
        },
        old = listing.head;
    await renameExperimentalDocument(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      documentId: pagedId(1000),
      name: 'Family record',
      personIds: {'family'},
      registerKeyRevocation: (_) {},
    );
    expect(store.inner.objects.length - preserved.length, 3);
    for (final entry in preserved.entries)
      expect(store.inner.objects[entry.key], entry.value);
    listing = await read(person: 'family');
    expect(listing.documents.single.name, 'Family record');
    expect(listing.documents.single.createdAtUtc, DateTime.utc(2020));
    expect(listing.documents.single.personIds, {'family'});
    await expectLater(
      renameExperimentalDocument(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        store: store,
        expectedHead: old,
        documentId: pagedId(1000),
        name: 'Stale change',
        registerKeyRevocation: (_) {},
      ),
      throwsStateError,
    );
    final trip = ExperimentalPrivateTrip(
      id: pagedHex(pagedId(700)),
      name: 'Generated trip',
      createdAtUtc: DateTime.utc(2026),
      updatedAtUtc: DateTime.utc(2026),
      travelerIds: {'family'},
      documentIds: {pagedHex(pagedId(1000)), pagedHex(pagedId(1001))},
    );
    await putExperimentalPrivateTrip(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      trip: trip,
      registerKeyRevocation: (_) {},
    );
    listing = await read();
    expect(listing.trips!.trips.single.documentIds, hasLength(2));
    await deleteExperimentalDocument(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      documentId: pagedId(1000),
      registerKeyRevocation: (_) {},
    );
    listing = await read();
    expect(listing.documents, hasLength(128));
    expect(listing.trips!.trips.single.documentIds, {pagedHex(pagedId(1001))});
    expect(store.inner.objects.containsKey(pagedHex(pagedId(100000))), isTrue);
    final session = fixture.session();
    try {
      final snapshot = await session.openSnapshot(
        head: listing.head,
        source: store,
      );
      final proof = await session.verifySnapshot(snapshot);
      expect(proof.historySnapshots, 5);
      expect(
        proof.objects.where(
          (o) => o.kind == ExperimentalPagedClosureKind.payload,
        ),
        hasLength(129),
      );
      snapshot.close();
    } finally {
      session.close();
    }
    await deleteExperimentalPrivateTrip(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      tripId: trip.id,
      registerKeyRevocation: (_) {},
    );
    expect((await read()).trips!.trips, isEmpty);
  });
  test(
    'paged deletion removes the final leaf and preserves historical originals',
    () async {
      await prepare(count: 1);
      final listing = await read();
      await deleteExperimentalDocument(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        store: store,
        expectedHead: listing.head,
        documentId: pagedId(1000),
        registerKeyRevocation: (_) {},
      );
      expect((await read()).documents, isEmpty);
      expect(
        store.inner.objects.containsKey(pagedHex(pagedId(100000))),
        isTrue,
      );
    },
  );
  test(
    'publication preflight failure is definite and never commits or resets',
    () async {
      await prepare(count: 3);
      final old = Uint8List.fromList(store.inner.head!);
      var reads = 0;
      store.beforeHead = () {
        if (++reads == 4)
          throw StateError('Synthetic publication preflight IO failure');
      };
      await expectLater(
        renameExperimentalDocument(
          sodium: sodium,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          store: store,
          expectedHead: old,
          documentId: pagedId(1000),
          name: 'Rejected rename',
          registerKeyRevocation: (_) {},
        ),
        throwsStateError,
      );
      expect(reads, 4);
      expect(store.commits, 0);
      expect(store.inner.head, old);
      store.beforeHead = null;
      expect((await read(newest: false)).documents.first.name, 'Generated 0');
    },
  );
  test(
    'genuine post-commit failure retains uncertain outcome and new head',
    () async {
      await prepare(count: 3);
      final old = Uint8List.fromList(store.inner.head!);
      store.inner.failAfterCommit = true;
      await expectLater(
        renameExperimentalDocument(
          sodium: sodium,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          store: store,
          expectedHead: old,
          documentId: pagedId(1000),
          name: 'Published rename',
          registerKeyRevocation: (_) {},
        ),
        throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
      );
      expect(store.commits, 1);
      expect(store.inner.head, isNot(old));
      expect(
        (await read(newest: false)).documents.first.name,
        'Published rename',
      );
    },
  );
  test(
    'head change during metadata read rejects stale UI projection',
    () async {
      await prepare();
      var changed = false;
      store.beforeRead = () async {
        if (!changed) {
          changed = true;
          store.inner.head![128] ^= 1;
        }
      };
      await expectLater(read(), throwsStateError);
      expect(store.commits, 0);
    },
  );
  test(
    '200 ordinary paged edits preserve ancestry beyond the legacy 128 boundary',
    () async {
      await prepare(count: 1);
      final originals = {
        for (final e in store.inner.objects.entries)
          e.key: Uint8List.fromList(e.value),
      };
      for (var edit = 1; edit <= 200; edit++) {
        await renameExperimentalDocument(
          sodium: sodium,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          store: store,
          expectedHead: store.inner.head!,
          documentId: pagedId(1000),
          name: 'Generated revision $edit',
          registerKeyRevocation: (_) {},
        );
      }
      final listing = await read();
      expect(listing.documents.single.name, 'Generated revision 200');
      expect(store.commits, 200);
      for (final e in originals.entries)
        expect(store.inner.objects[e.key], e.value);
      final fresh = fixture.session();
      try {
        final proof = await fresh.verifyTraversal(
          head: listing.head,
          publishedHead: listing.head,
          source: store,
          checkCurrent: () {},
        );
        expect(proof.historySnapshots, 201);
        expect(proof.recordCount, 1);
      } finally {
        fresh.close();
      }
    },
    timeout: Timeout(Duration(minutes: 2)),
  );
  test('10000 document metadata CRUD retains profile, owners, trips and complete history', () async {
    await prepare(count: 10000);
    var listing = await read();
    final original = {
      for (final e in store.inner.objects.entries)
        e.key: Uint8List.fromList(e.value),
    };
    final family = listing.household!.add(
      ExperimentalFamilyMember(id: 'family', name: 'Generated Family'),
    );
    await updateExperimentalPrivateHousehold(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      household: family,
      registerKeyRevocation: (_) {},
    );
    listing = await read();
    expect(listing.household!.people['family'], 'Generated Family');
    await renameExperimentalDocument(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      documentId: pagedId(1000),
      name: 'Generated family archive',
      personIds: {'family'},
      registerKeyRevocation: (_) {},
    );
    listing = await read(person: 'family');
    expect(listing.documents.single.name, 'Generated family archive');
    final trip = ExperimentalPrivateTrip(
      id: pagedHex(pagedId(700)),
      name: 'Generated historical trip',
      createdAtUtc: DateTime.utc(2026),
      updatedAtUtc: DateTime.utc(2026),
      travelerIds: {'family'},
      documentIds: {pagedHex(pagedId(1000))},
    );
    await putExperimentalPrivateTrip(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      trip: trip,
      registerKeyRevocation: (_) {},
    );
    listing = await read();
    expect(listing.trips!.trips.single.documentIds, {pagedHex(pagedId(1000))});
    await deleteExperimentalDocument(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      documentId: pagedId(1000),
      registerKeyRevocation: (_) {},
    );
    listing = await read();
    expect(listing.documents, hasLength(9999));
    expect(listing.trips!.trips.single.documentIds, isEmpty);
    await deleteExperimentalPrivateTrip(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      expectedHead: listing.head,
      tripId: trip.id,
      registerKeyRevocation: (_) {},
    );
    listing = await read();
    expect(listing.trips!.trips, isEmpty);
    for (final e in original.entries)
      expect(store.inner.objects[e.key], e.value);
    final fresh = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
    try {
      final proof = await fresh.verifyTraversal(
        head: listing.head,
        publishedHead: listing.head,
        source: store,
        checkCurrent: () {},
      );
      expect(proof.recordCount, 9999);
      expect(proof.historySnapshots, 6);
      expect(
        proof.objects.where(
          (o) => o.kind == ExperimentalPagedClosureKind.payload,
        ),
        hasLength(10000),
      );
    } finally {
      fresh.close();
    }
  }, timeout: Timeout(Duration(minutes: 4)));
}
