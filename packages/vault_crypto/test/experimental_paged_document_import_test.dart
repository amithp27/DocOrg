import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_session_cleanup.dart';

import 'experimental_verified_stream_replay_test.dart' show FaultKey;

import 'experimental_paged_wallet_read_test.dart' show ReadStore;
import 'support/paged_snapshot_fixture.dart';

final class ImportFaultKdf implements Kdf {
  ImportFaultKdf(this.inner, this.keys);
  final Kdf inner;
  final List<FaultKey> keys;
  @override
  SecureKey deriveFromKey({
    required SecureKey masterKey,
    required String context,
    required BigInt subkeyId,
    required int subkeyLen,
  }) {
    final key = FaultKey(
      inner.deriveFromKey(
        masterKey: masterKey,
        context: context,
        subkeyId: subkeyId,
        subkeyLen: subkeyLen,
      ),
    );
    keys.add(key);
    return key;
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected import KDF');
}

final class ImportFaultCrypto implements CryptoSumo {
  ImportFaultCrypto(this.inner, List<FaultKey> keys)
    : kdf = ImportFaultKdf(inner.kdf, keys);
  final CryptoSumo inner;
  @override
  final Kdf kdf;
  @override
  GenericHash get genericHash => inner.genericHash;
  @override
  Aead get aeadXChaCha20Poly1305IETF => inner.aeadXChaCha20Poly1305IETF;
  @override
  SecretStream get secretStream => inner.secretStream;
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected import crypto');
}

final class ImportFaultSodium implements SodiumSumo {
  ImportFaultSodium(this.inner) {
    crypto = ImportFaultCrypto(inner.crypto, keys);
  }
  final SodiumSumo inner;
  final keys = <FaultKey>[];
  @override
  late final CryptoSumo crypto;
  @override
  Randombytes get randombytes => inner.randombytes;
  @override
  bool memcmp(Uint8List a, Uint8List b) => inner.memcmp(a, b);
  @override
  SecureKey secureCopy(Uint8List bytes) {
    final key = FaultKey(inner.secureCopy(bytes));
    keys.add(key);
    return key;
  }

  @override
  SecureKey secureRandom(int bytes) {
    final key = FaultKey(inner.secureRandom(bytes));
    keys.add(key);
    return key;
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected synthetic SDK call');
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
  Future<void> prepare({int count = 3}) async {
    final records = await fixture.documents(count);
    await fixture.installPayloads(store);
    final keys = fixture.session();
    try {
      final candidate = keys.buildSnapshot(
        documents: records,
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(officialName: 'Generated Owner'),
        ),
        createdAtUtc: DateTime.utc(2026, 11, 18),
        nextObjectId: fixture.nextId,
      );
      await fixture.install(store, candidate);
      store.inner.head = candidate.head;
    } finally {
      keys.close();
      fixture.releaseInputKeys();
    }
  }

  Future<ExperimentalImportedDocument> add(
    Stream<Uint8List> source, {
    Set<String> people = const {'self'},
    Set<String> known = const {'self'},
    void Function(void Function()?)? register,
  }) => importExperimentalDocument(
    sodium: sodium,
    rootKey: fixture.root,
    vaultId: pagedId(1),
    store: store,
    plaintext: source,
    sourceDisplayName: 'Generated import.bin',
    friendlyName: 'Generated fresh import',
    customTypeName: 'Generated type',
    kind: ExperimentalDocumentKind.custom,
    personIds: people,
    knownPeople: known,
    reviewedHead: store.inner.head!,
    registerKeyRevocation: register ?? (_) {},
    now: () => DateTime.utc(2021),
  );
  Future<ExperimentalDocumentList> listing() => readExperimentalWalletDocuments(
    sodium: sodium,
    rootKey: fixture.root,
    vaultId: pagedId(1),
    store: store,
    registerKeyRevocation: (_) {},
  );
  test('existing import API adds129th encrypted file and replacement preserves history', () async {
    await prepare(count: 128);
    final original = {
      for (final e in store.inner.objects.entries)
        e.key: Uint8List.fromList(e.value),
    };
    final result = await add(
      Stream.fromIterable([
        Uint8List(65536)..fillRange(0, 65536, 7),
        Uint8List.fromList([8, 9]),
      ]),
    );
    expect(result.plaintextBytes, 65538);
    expect(result.createdAtUtc, DateTime.utc(2021));
    var docs = await listing();
    expect(docs.documents, hasLength(129));
    final added = docs.documents.singleWhere(
      (d) => pagedHex(d.documentId) == pagedHex(result.documentId),
    );
    expect(added.name, 'Generated fresh import');
    expect(added.customTypeName, 'Generated type');
    for (final entry in original.entries)
      expect(store.inner.objects[entry.key], entry.value);
    final oldPayload = added.payloadIds.single;
    await replaceExperimentalDocumentAsset(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      plaintext: Stream.value(Uint8List.fromList([3, 4, 5])),
      documentId: added.documentId,
      payloadId: oldPayload,
      reviewedHead: docs.head,
      registerKeyRevocation: (_) {},
    );
    docs = await listing();
    final replaced = docs.documents.singleWhere(
      (d) => pagedHex(d.documentId) == pagedHex(result.documentId),
    );
    expect(replaced.createdAtUtc, DateTime.utc(2021));
    expect(replaced.name, added.name);
    expect(replaced.payloadIds.single, isNot(oldPayload));
    expect(store.inner.objects.containsKey(pagedHex(oldPayload)), isTrue);
    final keys = fixture.session();
    try {
      final snapshot = await keys.openSnapshot(head: docs.head, source: store);
      final proof = await keys.verifySnapshot(snapshot);
      expect(proof.historySnapshots, 3);
      snapshot.close();
    } finally {
      keys.close();
    }
  });
  test('actual encrypted household rejects fabricated owner before reading provider data', () async {
    await prepare();
    var read = false;
    Stream<Uint8List> bytes() async* {
      read = true;
      yield Uint8List.fromList([1]);
    }

    await expectLater(
      add(bytes(), people: {'missing'}, known: {'missing'}),
      throwsStateError,
    );
    expect(read, isFalse);
    expect(store.commits, 0);
  });
  test(
    'empty, oversized chunks and interrupted sources never publish',
    () async {
      await prepare();
      final old = Uint8List.fromList(store.inner.head!);
      Stream<Uint8List> failure() async* {
        yield Uint8List.fromList([1, 2, 3]);
        throw StateError('Synthetic input failure');
      }

      for (final bytes in [
        const Stream<Uint8List>.empty(),
        Stream.value(Uint8List(65537)),
        failure(),
      ]) {
        await expectLater(
          add(bytes),
          throwsA(anyOf(isA<ArgumentError>(), isA<StateError>())),
        );
        expect(store.inner.head, old);
        expect(store.commits, 0);
      }
    },
  );
  test('revocation during input returns no result or publication and releases callback', () async {
    await prepare();
    final old = Uint8List.fromList(store.inner.head!),
        entered = Completer<void>(),
        release = Completer<void>();
    void Function()? revoke;
    Stream<Uint8List> bytes() async* {
      yield Uint8List.fromList([1, 2, 3]);
      entered.complete();
      await release.future;
      yield Uint8List.fromList([4]);
    }

    final outcome = expectLater(
      add(bytes(), register: (value) => revoke = value),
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
    expect(store.inner.head, old);
    expect(store.commits, 0);
    expect(fixture.root.runUnlockedSync((b) => b.length), 32);
  });
  for (final committed in [false, true]) {
    test(
      'cleanup retains enrolled ownership and exact publication status committed=$committed',
      () async {
        await prepare();
        final old = Uint8List.fromList(store.inner.head!),
            fault = ImportFaultSodium(sodium),
            root = fixture.root.copy();
        final cleanup = ExperimentalSessionCleanup(disposeRoot: root.dispose);
        void arm() {
          for (final key in fault.keys) key.failClose = true;
        }

        var reads = 0;
        if (committed) {
          store.beforeCommit = arm;
        } else {
          store.beforeHead = () {
            if (++reads == 2) {
              arm();
              throw StateError('Synthetic preflight failure');
            }
          };
        }
        Object? failure;
        try {
          await importExperimentalDocument(
            sodium: fault,
            rootKey: root,
            vaultId: pagedId(1),
            store: store,
            plaintext: Stream.value(Uint8List.fromList([7])),
            sourceDisplayName: 'Generated fault.bin',
            kind: ExperimentalDocumentKind.custom,
            personIds: {'self'},
            knownPeople: {'self'},
            reviewedHead: old,
            registerKeyRevocation: cleanup.register,
          );
          fail('Expected cleanup failure');
        } catch (error) {
          failure = error;
        }
        if (committed) {
          expect(failure, isA<ExperimentalCommitOutcomeUnknown>());
          expect(store.inner.head, isNot(old));
        } else {
          expect(failure, isA<ExperimentalPagedImportCleanupRequired>());
          expect(store.inner.head, old);
        }
        expect(fault.keys, isNotEmpty);
        expect(
          () => cleanup.finishOperation(completed: false),
          throwsA(isA<Exception>()),
        );
        expect(() => cleanup.checkActive(), throwsStateError);
        expect(cleanup.cleanupRequired, isTrue);
        for (final key in fault.keys) key.failClose = false;
        cleanup.revoke();
        expect(cleanup.cleanupRequired, isFalse);
        expect(() => cleanup.checkActive(), throwsStateError);
        store.beforeCommit = null;
        store.beforeHead = null;
        // A new owner can independently read the preserved/new committed head.
        expect((await listing()).documents.length, committed ? 4 : 3);
      },
    );
  }
  test(
    'preflight IO refusal stays definite; postcommit error stays uncertain',
    () async {
      await prepare();
      final old = Uint8List.fromList(store.inner.head!);
      var count = 0;
      store.beforeHead = () {
        if (++count == 2) throw StateError('Synthetic preflight IO refusal');
      };
      await expectLater(
        add(Stream.value(Uint8List.fromList([1]))),
        throwsStateError,
      );
      expect(store.commits, 0);
      expect(store.inner.head, old);
      store.beforeHead = null;
      store.inner.failAfterCommit = true;
      await expectLater(
        add(Stream.value(Uint8List.fromList([2]))),
        throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
      );
      expect(store.commits, 1);
      expect(store.inner.head, isNot(old));
      expect((await listing()).documents, hasLength(4));
    },
  );
  test('import and reupload in 10000-document wallet retain every original and history', () async {
    await prepare(count: 10000);
    final original = {
      for (final e in store.inner.objects.entries)
        e.key: Uint8List.fromList(e.value),
    };
    final result = await add(Stream.value(Uint8List.fromList([17, 18, 19])));
    var current = await listing();
    expect(current.documents, hasLength(10001));
    final added = current.documents.singleWhere(
      (doc) => pagedHex(doc.documentId) == pagedHex(result.documentId),
    );
    final firstPayload = added.payloadIds.single;
    await replaceExperimentalDocumentAsset(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: store,
      plaintext: Stream.value(Uint8List.fromList([20, 21])),
      documentId: added.documentId,
      payloadId: firstPayload,
      reviewedHead: current.head,
      registerKeyRevocation: (_) {},
    );
    current = await listing();
    expect(current.documents, hasLength(10001));
    final replacement = current.documents.singleWhere(
      (doc) => pagedHex(doc.documentId) == pagedHex(result.documentId),
    );
    expect(replacement.name, added.name);
    expect(replacement.createdAtUtc, added.createdAtUtc);
    expect(replacement.payloadIds.single, isNot(firstPayload));
    expect(store.inner.objects.containsKey(pagedHex(firstPayload)), isTrue);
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
        head: current.head,
        publishedHead: current.head,
        source: store,
        checkCurrent: () {},
      );
      expect(proof.recordCount, 10001);
      expect(proof.historySnapshots, 3);
    } finally {
      fresh.close();
    }
  }, timeout: Timeout(Duration(minutes: 2)));
}
