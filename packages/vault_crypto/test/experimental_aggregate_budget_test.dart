import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_history_budget.dart';
import 'package:vault_crypto/experimental_recovery_candidate.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/document_store_fixture.dart';

Uint8List id(int n) => Uint8List(16)
  ..[14] = n >> 8
  ..[15] = n & 255;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class FixedRandom implements Randombytes {
  FixedRandom(this.value);
  final Uint8List value;
  @override
  Uint8List buf(int size) {
    expect(size, 16);
    return Uint8List.fromList(value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected fixture random call');
}

final class CandidateSodium implements SodiumSumo {
  CandidateSodium(Uint8List value) : randombytes = FixedRandom(value);
  @override
  final Randombytes randombytes;
  var secretAllocations = 0;
  @override
  SecureKey secureRandom(int size) {
    secretAllocations++;
    throw StateError('Secret must not be allocated');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected fixture crypto call');
}

// Authenticated resource descriptors only: large historical payload objects are
// deliberately absent. This suite proves accounting, NOT backup payload health.
void main() {
  late SodiumSumo sodium;
  late SecureKey root, content;
  late Store store;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    content = sodium.secureRandom(32);
    store = Store();
  });
  tearDown(() {
    root.dispose();
    content.dispose();
  });

  ExperimentalCatalogDocument doc(
    int n,
    List<int> lengths, {
    int payloadOffset = 0,
    int digestByte = 0,
  }) => ExperimentalCatalogDocument(
    documentId: id(2000 + n),
    name: 'Generated',
    kind: ExperimentalDocumentKind.custom,
    createdAtUtc: DateTime.utc(2026),
    personIds: {'self'},
    assets: [
      for (var i = 0; i < lengths.length; i++)
        ExperimentalCatalogAsset(
          payloadId: id(5000 + payloadOffset + i),
          ciphertextBytes: lengths[i],
          digest: Uint8List(32)..[0] = digestByte,
          contentKey: content,
        ),
    ],
  );
  void revision(
    int n,
    List<ExperimentalCatalogDocument> docs, {
    bool genesis = false,
    bool legacy = false,
  }) {
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final sealed = keys.seal(
        snapshotId: id(40000 + n),
        catalogId: id(50000 + n),
        documents: docs,
        previousHead: legacy ? null : store.head,
        historyGenesis: genesis,
      );
      store.files[hex(id(50000 + n))] = sealed.catalog;
      store.head = sealed.head;
    } finally {
      keys.close();
    }
  }

  Future<ExperimentalMutationBudget> budget() =>
      requireExperimentalHistoryCapacity(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        head: store.head!,
        readObject: store.readObject,
        checkActive: () {},
      );
  void seedLarge(int lastLength) {
    store = Store();
    revision(0, [], genesis: true);
    revision(1, [
      for (var n = 0; n < 5; n++)
        doc(n, [
          for (var i = n * 8; i < (n * 8 + 8).clamp(0, 33); i++)
            i == 32 ? lastLength : ExperimentalBackupInventory.maxObjectBytes,
        ], payloadOffset: n * 8),
    ]);
    revision(2, []); // Logical deletion must not release retained capacity.
  }

  int candidateLength() {
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      return keys
          .seal(
            snapshotId: id(60000),
            catalogId: id(60001),
            previousHead: store.head,
            documents: [
              doc(999, [1], payloadOffset: 999),
            ],
          )
          .catalog
          .length;
    } finally {
      keys.close();
    }
  }

  Future<int> cipherLength(int bytes) async {
    var size = 0;
    await for (final chunk in ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: content,
      context: ExperimentalPayloadContext(
        vaultId: id(1),
        documentId: id(2),
        payloadId: id(3),
      ),
      plaintext: Stream.value(Uint8List(bytes)),
      checkActive: () {},
    )) {
      size += chunk.length;
    }
    return size;
  }

  Future<void> leaveRoom(int room) async {
    seedLarge(1);
    final initial = (await budget()).remainingCiphertextBytes(
      catalogBytes: candidateLength(),
      newPayloads: 1,
    );
    final adjusted = 1 + initial - room;
    expect(
      adjusted,
      inInclusiveRange(1, ExperimentalBackupInventory.maxObjectBytes),
    );
    seedLarge(adjusted);
    expect(
      (await budget()).remainingCiphertextBytes(
        catalogBytes: candidateLength(),
        newPayloads: 1,
      ),
      room,
    );
  }

  Future<void> add(Stream<Uint8List> source) async {
    await importExperimentalDocument(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: store,
      plaintext: source,
      sourceDisplayName: 'Generated',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
      registerKeyRevocation: (_) {},
    );
  }

  void unchanged(Uint8List head, Map<String, Uint8List> files) {
    expect(store.head, head);
    expect(store.commits, 0);
    for (final entry in files.entries) {
      expect(store.files[entry.key], entry.value);
    }
  }

  test('metadata budget counts deleted unique objects and complete catalog bundle without reading payloads', () async {
    seedLarge(13);
    final b = await budget();
    expect(b.completeHistory, isTrue);
    expect(b.snapshotCount, 3);
    expect(b.payloadCount, 33);
    expect(
      b.payloadBytes,
      32 * ExperimentalBackupInventory.maxObjectBytes + 13,
    );
    expect(
      b.catalogBundleBytes,
      7 +
          store.files.values.fold<int>(
            0,
            (n, bytes) => n + 129 + 4 + bytes.length,
          ),
    );
    expect(store.reads.every((key) => store.files.containsKey(key)), isTrue);
    expect(b.occupiedIdentities, contains(hex(id(5000))));
    expect(() => b.occupiedIdentities.add('changed'), throwsUnsupportedError);
  });
  test(
    'import may reach exact 8 GiB accounting boundary with old bytes retained',
    () async {
      await leaveRoom(await cipherLength(3));
      final files = Map.of(store.files);
      await add(Stream.value(Uint8List(3)));
      final b = await budget();
      expect(
        b.payloadBytes + b.catalogBundleBytes,
        ExperimentalBackupArchive.maxAggregateBytes,
      );
      expect(b.payloadCount, 34);
      expect(store.commits, 1);
      for (final entry in files.entries) {
        expect(store.files[entry.key], entry.value);
      }
    },
  );
  test('unknown-size source one byte over room retains original head and encrypted staging without catalog publication', () async {
    await leaveRoom(await cipherLength(3));
    final head = Uint8List.fromList(store.head!), files = Map.of(store.files);
    await expectLater(
      add(Stream.value(Uint8List(4))),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    unchanged(head, files);
    expect(store.installs, 1);
    expect(store.files.length, files.length + 1);
    expect(
      store.files.entries.where((e) => !files.containsKey(e.key)).single.value,
      isNotEmpty,
    );
  });
  test('zero room rejects before source consumption or staging', () async {
    await leaveRoom(0);
    final head = Uint8List.fromList(store.head!), files = Map.of(store.files);
    var consumed = false;
    Stream<Uint8List> source() async* {
      consumed = true;
      yield Uint8List(1);
    }

    await expectLater(
      add(source()),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    unchanged(head, files);
    expect(consumed, isFalse);
    expect(store.installs, 0);
  });
  test('negative candidate room refuses before source consumption', () async {
    await leaveRoom(0);
    final b = await budget();
    expect(
      () => b.remainingCiphertextBytes(catalogBytes: candidateLength() + 1),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    expect(store.installs, 0);
  });
  test(
    'metadata growth cannot publish after aggregate reaches its boundary',
    () async {
      await leaveRoom(await cipherLength(3));
      await add(Stream.value(Uint8List(3)));
      final head = Uint8List.fromList(store.head!), installs = store.installs;
      await expectLater(
        updateExperimentalPrivateHousehold(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          store: store,
          expectedHead: head,
          household: ExperimentalPrivateHousehold(
            profile: ExperimentalPrivateProfile(preferredName: 'Generated'),
          ),
          registerKeyRevocation: (_) {},
        ),
        throwsA(isA<ExperimentalHistoryCapacityReached>()),
      );
      expect(store.head, head);
      expect(store.installs, installs);
      expect(store.commits, 1);
    },
  );
  test(
    'retained references deduplicate only exact length and digest',
    () async {
      revision(0, [], genesis: true);
      revision(1, [
        doc(1, [123]),
      ]);
      revision(2, [
        doc(1, [123]),
      ]);
      final b = await budget();
      expect(b.payloadCount, 1);
      expect(b.payloadBytes, 123);
    },
  );
  for (final mismatch in ['length', 'digest']) {
    test(
      'conflicting retained $mismatch rejects accounting without payload IO',
      () async {
        revision(0, [], genesis: true);
        revision(1, [
          doc(1, [123]),
        ]);
        revision(2, [
          doc(1, [
            mismatch == 'length' ? 124 : 123,
          ], digestByte: mismatch == 'digest' ? 1 : 0),
        ]);
        await expectLater(budget(), throwsFormatException);
        expect(store.installs, 0);
        expect(store.commits, 0);
      },
    );
  }
  test('legacy anchor exposes known resource facts without claiming complete history', () async {
    revision(0, [
      doc(1, [123]),
    ], legacy: true);
    final b = await budget();
    expect(b.completeHistory, isFalse);
    expect(b.payloadBytes, 123);
    expect(b.snapshotCount, 1);
  });
  test('logical deletion cannot erase retained accounting to bypass the aggregate cap', () async {
    await leaveRoom(await cipherLength(3));
    await add(Stream.value(Uint8List(3)));
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    late Uint8List document;
    try {
      final head = keys.openHead(store.head!);
      document = keys
          .documents(keys.openCatalog(head, store.files[hex(head.catalogId)]!))
          .single
          .documentId;
    } finally {
      keys.close();
    }
    final before = Uint8List.fromList(store.head!), installs = store.installs;
    await expectLater(
      deleteExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        documentId: document,
        expectedHead: before,
        registerKeyRevocation: (_) {},
      ),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    expect(store.head, before);
    expect(store.installs, installs);
    expect(store.commits, 1);
  });
  test('historical payload cannot alias a newer catalog object', () async {
    revision(0, [], genesis: true);
    revision(1, [
      doc(1, [123], payloadOffset: 45002),
    ]);
    revision(2, []);
    await expectLater(budget(), throwsFormatException);
    expect(store.installs, 0);
  });
  test('already overfull retained entry union rejects without source reads or writes', () async {
    revision(0, [], genesis: true);
    for (var batch = 0; batch < 2; batch++) {
      final count = batch == 0 ? 512 : 511;
      revision(batch + 1, [
        for (var n = 0; n < (count + 7) ~/ 8; n++)
          doc(
            batch * 100 + n,
            List.filled((count - n * 8).clamp(0, 8), 1),
            payloadOffset: batch * 512 + n * 8,
          ),
      ]);
    }
    revision(3, []);
    final before = Uint8List.fromList(store.head!), files = Map.of(store.files);
    await expectLater(
      budget(),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    unchanged(before, files);
    expect(store.installs, 0);
  });
  test(
    'recovery identity collision refuses before allocating a kit secret',
    () {
      revision(0, [], genesis: true);
      final observed = CandidateSodium(id(5000));
      expect(
        () => ExperimentalRecoveryKitCandidate.create(
          sodium: observed,
          rootKey: root,
          vaultId: id(1),
          reviewedHead: store.head!,
          unavailableIdentities: {hex(id(5000))},
        ),
        throwsStateError,
      );
      expect(observed.secretAllocations, 0);
    },
  );
  test('1022 retained payload slots refuse an additional import before reading source', () async {
    revision(0, [], genesis: true);
    for (var batch = 0; batch < 2; batch++) {
      final count = batch == 0 ? 512 : 510;
      revision(batch + 1, [
        for (var n = 0; n < (count + 7) ~/ 8; n++)
          doc(
            batch * 100 + n,
            List.filled((count - n * 8).clamp(0, 8), 1),
            payloadOffset: batch * 512 + n * 8,
          ),
      ]);
    }
    revision(3, []);
    final b = await budget();
    expect(b.payloadCount, 1022);
    expect(
      b.remainingCiphertextBytes(catalogBytes: candidateLength()),
      greaterThan(0),
    );
    var consumed = false;
    Stream<Uint8List> source() async* {
      consumed = true;
      yield Uint8List(1);
    }

    final head = Uint8List.fromList(store.head!), files = Map.of(store.files);
    await expectLater(
      add(source()),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    unchanged(head, files);
    expect(consumed, isFalse);
    expect(store.installs, 0);
  });
}
