import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/document_store_fixture.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late Store store;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    store = Store();
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final base = keys.seal(
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
      );
      store.head = base.head;
      store.files[hex(id(3))] = base.catalog;
    } finally {
      keys.close();
    }
  });
  tearDown(() => root.dispose());
  Future<ExperimentalDocumentList> list() => readExperimentalWalletDocuments(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: store,
    registerKeyRevocation: (_) {},
  );
  Future<void> household({bool family = true}) =>
      updateExperimentalPrivateHousehold(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: store.head!,
        registerKeyRevocation: (_) {},
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(preferredName: 'Fictional owner'),
          members: [
            if (family)
              ExperimentalFamilyMember(
                id: 'family',
                name: 'Fictional traveler',
              ),
          ],
        ),
      );
  Future<void> add() => importExperimentalDocument(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: store,
    plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
    sourceDisplayName: 'generated.bin',
    kind: ExperimentalDocumentKind.insurance,
    personIds: {'self'},
    knownPeople: {'self'},
    registerKeyRevocation: (_) {},
  );
  ExperimentalPrivateTrip trip({
    Set<String> people = const {'self'},
    Set<String> docs = const {},
    String name = 'Fictional private holiday',
  }) => ExperimentalPrivateTrip(
    id: hex(id(9)),
    name: name,
    createdAtUtc: DateTime.utc(2026),
    updatedAtUtc: DateTime.utc(2026),
    travelerIds: people,
    documentIds: docs,
  );
  Future<void> put(ExperimentalPrivateTrip value, {Uint8List? head}) =>
      putExperimentalPrivateTrip(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: head ?? store.head!,
        trip: value,
        registerKeyRevocation: (_) {},
      );
  for (final legacyVersion in [1, 2, 3]) {
    final withFamily = legacyVersion >= 2;
    test(
      'V$legacyVersion migrates to encrypted trips/history preserving payload/profile and original objects',
      () async {
        if (withFamily) await household();
        await add();
        // Manufacture an actual nonempty legacy catalog, not an already
        // upgraded result of the current importer, for this migration check.
        final legacyKeys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
        );
        try {
          final active = legacyKeys.openHead(store.head!);
          final opened = legacyKeys.openCatalog(
            active,
            store.files[hex(active.catalogId)]!,
          );
          final legacy = legacyKeys.seal(
            snapshotId: id(12),
            catalogId: id(13),
            documents: legacyKeys.documents(opened),
            household: withFamily ? legacyKeys.household(opened) : null,
            trips: legacyVersion == 3
                ? ExperimentalPrivateTrips([
                    trip(
                      docs: {
                        hex(legacyKeys.documents(opened).single.documentId),
                      },
                    ),
                  ])
                : null,
          );
          expect(legacy.catalog[4], legacyVersion);
          store.files[hex(id(13))] = legacy.catalog;
          store.head = legacy.head;
        } finally {
          legacyKeys.close();
        }
        final before = await list();
        final oldHead = Uint8List.fromList(store.head!);
        final oldFiles = Map<String, Uint8List>.from(store.files);
        await put(trip(docs: {hex(before.documents.first.documentId)}));
        final after = await list();
        expect(after.trips!.trips.single.name, 'Fictional private holiday');
        expect(
          after.documents.map((d) => hex(d.documentId)),
          before.documents.map((d) => hex(d.documentId)),
        );
        expect(
          after.household?.profile.preferredName,
          withFamily ? 'Fictional owner' : null,
        );
        expect(store.head, isNot(oldHead));
        for (final entry in oldFiles.entries) {
          expect(store.files[entry.key], entry.value);
        }
        for (final bytes in store.files.values) {
          expect(
            utf8
                .decode(bytes, allowMalformed: true)
                .contains('Fictional private holiday'),
            isFalse,
          );
        }
        final keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
        );
        try {
          expect(store.files[hex(keys.openHead(store.head!).catalogId)]![4], 4);
        } finally {
          keys.close();
        }
      },
    );
  }
  test('imports and household edits preserve trips; document deletion unlinks every trip atomically', () async {
    await household();
    await add();
    final initial = await list();
    final doc = initial.documents.single;
    await put(trip(people: {'self', 'family'}, docs: {hex(doc.documentId)}));
    await add();
    await household();
    final before = await list();
    expect(before.trips!.trips.single.documentIds, {hex(doc.documentId)});
    await deleteExperimentalDocument(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: store,
      documentId: doc.documentId,
      expectedHead: before.head,
      registerKeyRevocation: (_) {},
    );
    final after = await list();
    expect(after.documents.length, 1);
    expect(after.trips!.trips.single.documentIds, isEmpty);
    expect(after.trips!.trips.single.travelerIds, {'self', 'family'});
    expect(store.files[hex(doc.payloadIds.single)], isNotNull);
  });
  test(
    'unknown trip references and removing a tagged member refuse publication',
    () async {
      await household();
      final head = Uint8List.fromList(store.head!);
      final count = store.installs;
      await expectLater(put(trip(people: {'unknown'})), throwsStateError);
      await expectLater(put(trip(docs: {hex(id(88))})), throwsStateError);
      expect(store.head, head);
      expect(store.installs, count);
      await put(trip(people: {'family'}));
      final tagged = Uint8List.fromList(store.head!);
      await expectLater(household(family: false), throwsStateError);
      expect(store.head, tagged);
    },
  );
  test('stale trip writes, missing payload and revocation preserve the committed head', () async {
    await add();
    final initial = await list();
    await put(trip());
    final saved = Uint8List.fromList(store.head!);
    await expectLater(
      put(trip(name: 'stale'), head: initial.head),
      throwsStateError,
    );
    final payload = hex(initial.documents.single.payloadIds.single);
    final bytes = store.files.remove(payload)!;
    await expectLater(put(trip(name: 'missing payload')), throwsStateError);
    expect(store.head, saved);
    store.files[payload] = bytes;
    store.revokeDuringWrite = true;
    await expectLater(put(trip(name: 'revoked')), throwsStateError);
    expect(store.head, saved);
  });
  test('trip deletion removes links only; uncertain publication requires reconciliation', () async {
    await add();
    await put(trip());
    final before = await list();
    store.failAfterCommit = true;
    await expectLater(
      deleteExperimentalPrivateTrip(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: before.head,
        tripId: hex(id(9)),
        registerKeyRevocation: (_) {},
      ),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    final after = await list();
    expect(after.trips!.trips, isEmpty);
    expect(after.documents.length, 1);
    expect(
      store.files[hex(after.documents.single.payloadIds.single)],
      isNotNull,
    );
  });
}
