import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/document_store_fixture.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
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
      final legacy = keys.seal(
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
      );
      store.head = legacy.head;
      store.files[hex(id(3))] = legacy.catalog;
    } finally {
      keys.close();
    }
  });
  tearDown(() => root.dispose());
  ExperimentalPrivateHousehold household([
    String name = 'Fictional Private Owner',
  ]) => ExperimentalPrivateHousehold(
    profile: ExperimentalPrivateProfile(
      preferredName: name,
      officialName: 'Fictional Official Name',
      birthDate: '2000-02-29',
      address: 'Generated private address',
      languageTag: 'hi',
    ),
    members: [
      ExperimentalFamilyMember(id: 'family', name: 'Fictional Family Member'),
    ],
  );
  Future<ExperimentalDocumentList> list({String query = ''}) =>
      readExperimentalWalletDocuments(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        registerKeyRevocation: (_) {},
        query: query,
        personLabels: {
          'family': 'Stale label must not override encrypted registry',
        },
      );
  Future<void> update(
    ExperimentalPrivateHousehold value, {
    Uint8List? reviewed,
  }) => updateExperimentalPrivateHousehold(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: store,
    expectedHead: reviewed ?? store.head!,
    household: value,
    registerKeyRevocation: (_) {},
  );
  Future<ExperimentalImportedDocument> add({
    Set<String> people = const {'self'},
    Stream<Uint8List>? source,
  }) => importExperimentalDocument(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: store,
    plaintext: source ?? Stream.value(Uint8List.fromList([7, 8, 9])),
    sourceDisplayName: 'generated.bin',
    friendlyName: 'Generated policy',
    kind: ExperimentalDocumentKind.insurance,
    personIds: people,
    knownPeople: {'self', 'family', 'unknown'},
    registerKeyRevocation: (_) {},
  );
  test('V1 upgrades to encrypted household V2 without replacing any document payload', () async {
    expect((await list()).household, isNull);
    final first = await add(people: {'self', 'family'});
    final before = await list();
    final payload = hex(before.documents.single.payloadIds.single),
        bytes = Uint8List.fromList(
          store.files[hex(before.documents.single.payloadIds.single)]!,
        );
    await update(household());
    final after = await list();
    expect(after.documents.single.documentId, first.documentId);
    expect(store.files[payload], bytes);
    expect(after.household!.profile.preferredName, 'Fictional Private Owner');
    expect(after.documents.single.personIds, {'self', 'family'});
    for (final value in store.files.values) {
      final readable = utf8.decode(value, allowMalformed: true);
      expect(readable.contains('Fictional Private Owner'), isFalse);
      expect(readable.contains('Generated private address'), isFalse);
    }
    expect((await list(query: 'Family Member')).documents.length, 1);
    expect((await list(query: 'Stale label')).documents, isEmpty);
  });
  test(
    'import and logical delete preserve profile and stable family identity',
    () async {
      await update(household());
      final first = await add(people: {'family'});
      await add();
      final current = await list();
      await deleteExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        documentId: first.documentId,
        expectedHead: current.head,
        registerKeyRevocation: (_) {},
      );
      final after = await list();
      expect(after.documents.length, 1);
      expect(after.household!.profile.preferredName, 'Fictional Private Owner');
      expect(after.household!.members.single.id, 'family');
    },
  );
  test('dangling family changes and spoofed knownPeople reject before publication/source read', () async {
    await update(household());
    await add(people: {'family'});
    final before = Uint8List.fromList(store.head!);
    final removed = ExperimentalPrivateHousehold(profile: household().profile);
    await expectLater(update(removed), throwsStateError);
    expect(store.head, before);
    var consumed = false;
    Stream<Uint8List> source() async* {
      consumed = true;
      yield Uint8List.fromList([1]);
    }

    await expectLater(
      add(people: {'unknown'}, source: source()),
      throwsStateError,
    );
    expect(consumed, isFalse);
    expect(store.head, before);
  });
  test('missing referenced payload blocks profile publication and supports safe retry', () async {
    await update(household());
    await add();
    final current = await list();
    final payload = hex(current.documents.single.payloadIds.single),
        saved = store.files.remove(
          hex(current.documents.single.payloadIds.single),
        )!;
    await expectLater(
      update(household('Changed fictional name')),
      throwsStateError,
    );
    expect(store.head, current.head);
    store.files[payload] = saved;
    await update(household('Changed fictional name'));
    expect(
      (await list()).household!.profile.preferredName,
      'Changed fictional name',
    );
  });
  test(
    'stale head and cancellation cannot replace the committed household',
    () async {
      final old = Uint8List.fromList(store.head!);
      await update(household());
      final good = Uint8List.fromList(store.head!);
      await expectLater(
        update(household('Stale fictional name'), reviewed: old),
        throwsStateError,
      );
      expect(store.head, good);
      store.revokeDuringWrite = true;
      await expectLater(
        update(household('Cancelled fictional name')),
        throwsStateError,
      );
      expect(store.head, good);
      store.revokeDuringWrite = false;
      expect(
        (await list()).household!.profile.preferredName,
        'Fictional Private Owner',
      );
    },
  );
  test('post-publication error is uncertain and reopening recovers exact committed profile', () async {
    await update(household());
    final old = Uint8List.fromList(store.head!);
    store.failAfterCommit = true;
    await expectLater(
      update(household('Published fictional name')),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    store.failAfterCommit = false;
    expect(store.head, isNot(old));
    expect(
      (await list()).household!.profile.preferredName,
      'Published fictional name',
    );
    await expectLater(
      update(household('Stale retry'), reviewed: old),
      throwsStateError,
    );
  });
}
