import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_paged_manifest.dart';
import 'package:vault_crypto/experimental_paged_manifest_cipher.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_verified_stream_replay_test.dart' show FaultKey;

Uint8List id(int n) =>
    Uint8List(16)..buffer.asByteData().setUint32(12, n, Endian.big);
String hex(Uint8List v) =>
    v.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class Sink implements ExperimentalPlaintextQuarantine {
  int bytes = 0, discards = 0;
  @override
  Future<void> append(Uint8List value) async {
    bytes += value.length;
  }

  @override
  Future<void> discard() async {
    discards++;
  }
}

final class CopyFaultSodium implements SodiumSumo {
  CopyFaultSodium(this.inner);
  final SodiumSumo inner;
  final keys = <FaultKey>[];
  int copies = 0;
  int? failAt;
  bool failClose = false;
  void Function()? afterCopy;
  @override
  CryptoSumo get crypto => inner.crypto;
  @override
  Randombytes get randombytes => inner.randombytes;
  @override
  bool memcmp(Uint8List a, Uint8List b) => inner.memcmp(a, b);
  @override
  SecureKey secureCopy(Uint8List value) {
    if (copies++ == failAt) throw StateError('Synthetic copy failure');
    final key = FaultKey(inner.secureCopy(value))..failClose = failClose;
    keys.add(key);
    afterCopy?.call();
    return key;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected SDK call');
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late ExperimentalPagedWalletSession session;
  final inputs = <SecureKey>[], others = <ExperimentalPagedWalletSession>[];
  final objects = <String, Uint8List>{};
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    session = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
  });
  tearDown(() {
    for (final other in others) other.close();
    others.clear();
    session.close();
    for (final key in inputs) key.dispose();
    inputs.clear();
    root.dispose();
    objects.clear();
  });
  Future<List<ExperimentalCatalogDocument>> records(int count) async {
    final result = <ExperimentalCatalogDocument>[];
    for (var at = 0; at < count; at++) {
      final key = sodium.secureRandom(32);
      inputs.add(key);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: key,
        context: ExperimentalPayloadContext(
          vaultId: id(1),
          documentId: id(1000 + at),
          payloadId: id(100000 + at),
        ),
        plaintext: Stream.value(Uint8List.fromList([at % 256, (at + 1) % 256])),
        checkActive: () {},
      ))
        bytes.add(chunk);
      final encrypted = bytes.takeBytes();
      objects[hex(id(100000 + at))] = encrypted;
      result.add(
        ExperimentalCatalogDocument(
          documentId: id(1000 + at),
          name: 'Generated $at',
          kind: ExperimentalDocumentKind.custom,
          customTypeName: 'Generated proof',
          createdAtUtc: DateTime.utc(2020),
          updatedAtUtc: DateTime.utc(2026, 11, 17),
          personIds: {'self'},
          assets: [
            ExperimentalCatalogAsset(
              payloadId: id(100000 + at),
              ciphertextBytes: encrypted.length,
              digest: sodium.crypto.genericHash.call(
                message: encrypted,
                outLen: 32,
              ),
              contentKey: key,
              fileMetadata: ExperimentalDocumentFileMetadata(
                sourceName: 'Generated $at.bin',
                declaredMediaType: 'application/octet-stream',
                importedAtUtc: DateTime.utc(2026, 11, 17),
              ),
            ),
          ],
        ),
      );
    }
    return result;
  }

  ExperimentalPagedReference changed(
    ExperimentalPagedReference r, {
    Uint8List? digest,
    int? count,
    Uint8List? first,
  }) => ExperimentalPagedReference(
    kind: r.kind,
    objectId: r.objectId,
    ciphertextBytes: r.ciphertextBytes,
    digest: digest ?? r.digest,
    recordCount: count ?? r.recordCount,
    firstRecordId: first ?? r.firstRecordId,
    lastRecordId: r.lastRecordId,
  );

  test(
    '129 actual encrypted documents pack, close and reopen with usable keys',
    () async {
      final docs = await records(129);
      var next = 900000;
      final pages = session.packRecords(
        documents: docs,
        nextPageId: () => id(next++),
      );
      expect(pages.map((p) => p.reference.recordCount), [128, 1]);
      for (final key in inputs) key.dispose();
      inputs.clear();
      session.close();
      final fresh = ExperimentalPagedWalletSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      others.add(fresh);
      final sinks = <Sink>[];
      var count = 0;
      for (final encrypted in pages) {
        final page = fresh.openRecords(
          reference: encrypted.reference,
          ciphertext: encrypted.ciphertext,
        );
        count += page.documents.length;
        final proof = await fresh.verifyRecords(
          page,
          readCiphertext: (key) => Stream.value(objects[hex(key)]!),
          createQuarantine: () {
            final sink = Sink();
            sinks.add(sink);
            return sink;
          },
        );
        fresh.requireVerifiedRecords(proof, page);
        expect(page.documents.last.customTypeName, 'Generated proof');
        expect(
          page.documents.last.assets.single.fileMetadata!.declaredMediaType,
          'application/octet-stream',
        );
        page.close();
        expect(() => page.documents, throwsStateError);
        expect(
          () => fresh.requireVerifiedRecords(proof, page),
          throwsStateError,
        );
      }
      expect(count, 129);
      expect(sinks.length, 129);
      expect(sinks.every((s) => s.bytes == 2 && s.discards == 1), isTrue);
    },
  );

  test(
    'record kind, range, count and recomputed-digest tampering are refused',
    () async {
      final docs = await records(2),
          cipher = session.sealRecords(objectId: id(900000), documents: docs);
      expect(
        () => session.openRecords(
          reference: changed(cipher.reference, first: id(999)),
          ciphertext: cipher.ciphertext,
        ),
        throwsFormatException,
      );
      final wrongCount = ExperimentalPagedReference(
        kind: ExperimentalPagedObjectKind.records,
        objectId: cipher.reference.objectId,
        ciphertextBytes: cipher.reference.ciphertextBytes,
        digest: cipher.reference.digest,
        recordCount: 1,
        firstRecordId: id(1000),
        lastRecordId: id(1000),
      );
      expect(
        () => session.openRecords(
          reference: wrongCount,
          ciphertext: cipher.ciphertext,
        ),
        throwsFormatException,
      );
      final corrupt = cipher.ciphertext..[cipher.ciphertext.length - 1] ^= 1;
      final digest = sodium.crypto.genericHash.call(
        message: corrupt,
        outLen: 32,
      );
      expect(
        () => session.openRecords(
          reference: changed(cipher.reference, digest: digest),
          ciphertext: corrupt,
        ),
        throwsA(anything),
      );
      final page = session.openRecords(
        reference: cipher.reference,
        ciphertext: cipher.ciphertext,
      );
      expect(page.documents.length, 2);
      page.close();
    },
  );

  test(
    'typed private metadata roundtrips without pretending global closure',
    () {
      final home = session.sealHousehold(
        id(800000),
        ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            officialName: 'Generated household',
          ),
        ),
      );
      final trips = session.sealTrips(id(800001), ExperimentalPrivateTrips([]));
      final recovery = session.sealRecovery(
        id(800002),
        ExperimentalRecoveryRegistry(vaultId: id(1), registrations: []),
      );
      expect(
        session
            .openHousehold(home.reference, home.ciphertext)
            .profile
            .officialName,
        'Generated household',
      );
      expect(
        session.openTrips(trips.reference, trips.ciphertext).trips,
        isEmpty,
      );
      expect(
        session.openRecovery(recovery.reference, recovery.ciphertext).entries,
        isEmpty,
      );
      expect(
        () => session.openHousehold(trips.reference, trips.ciphertext),
        throwsFormatException,
      );
      expect(
        () => session.sealRecovery(
          id(800003),
          ExperimentalRecoveryRegistry(vaultId: id(2), registrations: []),
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'failed key allocation releases earlier keys and leaves root usable',
    () async {
      final sealed = session.sealRecords(
        objectId: id(900000),
        documents: await records(2),
      );
      final sdk = CopyFaultSodium(sodium)..failAt = 1;
      final other = ExperimentalPagedWalletSession.open(
        sodium: sdk,
        rootKey: root,
        vaultId: id(1),
      );
      others.add(other);
      expect(
        () => other.openRecords(
          reference: sealed.reference,
          ciphertext: sealed.ciphertext,
        ),
        throwsStateError,
      );
      expect(sdk.keys.single.closes, 1);
      sdk.failAt = null;
      final page = other.openRecords(
        reference: sealed.reference,
        ciphertext: sealed.ciphertext,
      );
      expect(page.documents.length, 2);
      page.close();
    },
  );

  test('bounded key owners release budget on page close', () async {
    final sealed = session.sealRecords(
      objectId: id(900000),
      documents: await records(2),
    );
    final sdk = CopyFaultSodium(sodium);
    final other = ExperimentalPagedWalletSession.open(
      sodium: sdk,
      rootKey: root,
      vaultId: id(1),
      keyBudget: 2,
    );
    others.add(other);
    final first = other.openRecords(
      reference: sealed.reference,
      ciphertext: sealed.ciphertext,
    );
    expect(
      () => other.openRecords(
        reference: sealed.reference,
        ciphertext: sealed.ciphertext,
      ),
      throwsFormatException,
    );
    expect(sdk.keys.length, 2);
    first.close();
    other
        .openRecords(reference: sealed.reference, ciphertext: sealed.ciphertext)
        .close();
    expect(sdk.keys.every((k) => k.closes == 1), isTrue);
  });

  test(
    'late key allocation after reentrant close is registered and released',
    () async {
      final sealed = session.sealRecords(
        objectId: id(900000),
        documents: await records(1),
      );
      final sdk = CopyFaultSodium(sodium);
      final other = ExperimentalPagedWalletSession.open(
        sodium: sdk,
        rootKey: root,
        vaultId: id(1),
      );
      others.add(other);
      sdk.afterCopy = other.close;
      expect(
        () => other.openRecords(
          reference: sealed.reference,
          ciphertext: sealed.ciphertext,
        ),
        throwsStateError,
      );
      expect(sdk.keys.single.closes, 1);
    },
  );

  test(
    'malformed authenticated page retains failed disposal for exact retry',
    () async {
      final sealed = session.sealRecords(
        objectId: id(900000),
        documents: await records(2),
      );
      final raw = ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      final plain = raw.openObject(
        reference: sealed.reference,
        ciphertext: sealed.ciphertext,
      );
      final bad = raw.sealObject(
        objectId: sealed.reference.objectId,
        kind: ExperimentalPagedObjectKind.records,
        plaintext: Uint8List.sublistView(plain, 0, plain.length - 1),
      );
      plain.fillRange(0, plain.length, 0);
      raw.close();
      final ref = ExperimentalPagedReference(
        kind: ExperimentalPagedObjectKind.records,
        objectId: sealed.reference.objectId,
        ciphertextBytes: bad.ciphertextBytes,
        digest: bad.digest,
        recordCount: 2,
        firstRecordId: id(1000),
        lastRecordId: id(1001),
      );
      final sdk = CopyFaultSodium(sodium)..failClose = true;
      final other = ExperimentalPagedWalletSession.open(
        sodium: sdk,
        rootKey: root,
        vaultId: id(1),
      );
      others.add(other);
      try {
        other.openRecords(reference: ref, ciphertext: bad.ciphertext);
        fail('Expected cleanup owner');
      } on ExperimentalPagedRecordCleanupRequired catch (error) {
        expect(sdk.keys, isNotEmpty);
        expect(
          () => other.openRecords(
            reference: sealed.reference,
            ciphertext: sealed.ciphertext,
          ),
          throwsStateError,
        );
        for (final key in sdk.keys) key.failClose = false;
        error.retryClose();
      }
    },
  );

  test('page closed or foreign proofs cannot authorize verification', () async {
    final sealed = session.sealRecords(
      objectId: id(900000),
      documents: await records(1),
    );
    final page = session.openRecords(
      reference: sealed.reference,
      ciphertext: sealed.ciphertext,
    );
    final other = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    others.add(other);
    await expectLater(
      other.verifyRecords(
        page,
        readCiphertext: (k) => Stream.value(objects[hex(k)]!),
        createQuarantine: Sink.new,
      ),
      throwsStateError,
    );
    page.close();
    expect(() => page.documents, throwsStateError);
  });

  test(
    'legacy catalog still refuses 129 records while packed pages accept them',
    () async {
      final docs = await records(129);
      final legacy = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        expect(
          () =>
              legacy.seal(snapshotId: id(2), catalogId: id(3), documents: docs),
          throwsFormatException,
        );
      } finally {
        legacy.close();
      }
      expect(
        () => session.sealRecords(objectId: id(900000), documents: docs),
        throwsFormatException,
      );
    },
  );

  test(
    'packing splits on 64KiB encoded bytes before the 128-record ceiling',
    () async {
      await records(1);
      final key = inputs.single;
      // Serialization-size fixture only; these declared payloads are not files.
      final large = [
        for (var n = 0; n < 128; n++)
          ExperimentalCatalogDocument(
            documentId: id(2000 + n),
            name: 'Generated large $n',
            kind: ExperimentalDocumentKind.custom,
            createdAtUtc: DateTime.utc(2026),
            personIds: {'self'},
            assets: [
              for (var a = 0; a < 8; a++)
                ExperimentalCatalogAsset(
                  payloadId: id(200000 + n * 8 + a),
                  ciphertextBytes: 100,
                  digest: Uint8List(32),
                  contentKey: key,
                  fileMetadata: ExperimentalDocumentFileMetadata(
                    sourceName: '${List.filled(130, 'é').join()}.pdf',
                    declaredMediaType: 'application/pdf',
                    importedAtUtc: DateTime.utc(2026),
                  ),
                ),
            ],
          ),
      ];
      expect(
        () => session.sealRecords(objectId: id(900000), documents: large),
        throwsFormatException,
      );
      var next = 900000;
      final packed = session.packRecords(
        documents: large,
        nextPageId: () => id(next++),
      );
      expect(packed.length, greaterThan(1));
      expect(packed.every((p) => p.reference.recordCount < 128), isTrue);
      var seen = 0;
      for (final value in packed) {
        expect(
          value.reference.ciphertextBytes,
          lessThanOrEqualTo(ExperimentalPagedManifestCipher.maxCiphertextBytes),
        );
        final page = session.openRecords(
          reference: value.reference,
          ciphertext: value.ciphertext,
        );
        seen += page.documents.length;
        page.close();
      }
      expect(seen, 128);
    },
  );
}
