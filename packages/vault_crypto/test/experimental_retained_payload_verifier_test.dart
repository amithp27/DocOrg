import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_retained_history.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_retained_backup.dart';
import 'package:vault_crypto/experimental_enrollment_restore.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'experimental_wallet_catalog_test.dart' show Sink;
import 'experimental_local_repair_test.dart' show Fixture;
import 'experimental_user_restore_test.dart' show FreshPort;

Uint8List id(int n) => Uint8List(16)
  ..[14] = n >> 8
  ..[15] = n & 255;

final class ObservedKey implements SecureKey {
  ObservedKey(this.inner, this.failClose);
  final SecureKey inner;
  final bool Function() failClose;
  bool disposed = false;
  bool allowClose = false;
  int closeAttempts = 0;
  @override
  int get length => 32;
  void check() {
    if (disposed) throw StateError('Disposed generated key');
  }

  @override
  T runUnlockedSync<T>(SecureCallbackFn<T> fn, {bool writable = false}) {
    check();
    return inner.runUnlockedSync(fn, writable: writable);
  }

  @override
  FutureOr<T> runUnlockedAsync<T>(
    SecureCallbackFn<FutureOr<T>> fn, {
    bool writable = false,
  }) {
    check();
    return inner.runUnlockedAsync(fn, writable: writable);
  }

  @override
  Uint8List extractBytes() {
    check();
    return inner.extractBytes();
  }

  @override
  SecureKey copy() {
    check();
    return inner.copy();
  }

  @override
  void dispose() {
    if (disposed) return;
    closeAttempts++;
    if (!allowClose && failClose())
      throw StateError('Generated transient cleanup failure');
    inner.dispose();
    disposed = true;
  }
}

final class ObservedKdf implements Kdf {
  ObservedKdf(this.inner);
  final Kdf inner;
  bool failClose = false;
  bool observeAll = false;
  final created = <ObservedKey>[];
  @override
  SecureKey deriveFromKey({
    required SecureKey masterKey,
    required String context,
    required BigInt subkeyId,
    required int subkeyLen,
  }) {
    final key = inner.deriveFromKey(
      masterKey: masterKey,
      context: context,
      subkeyId: subkeyId,
      subkeyLen: subkeyLen,
    );
    if (!observeAll &&
        context != ExperimentalRetainedPayloadVerifier.proofKdfContext)
      return key;
    final owned = ObservedKey(key, () => failClose);
    created.add(owned);
    return owned;
  }

  @override
  dynamic noSuchMethod(Invocation value) =>
      throw UnsupportedError('Unexpected generated KDF call');
}

final class ObservedAead implements Aead {
  ObservedAead(this.inner);
  final Aead inner;
  bool malformed = false;
  Uint8List? captured;
  @override
  Uint8List encrypt({
    required Uint8List message,
    required Uint8List nonce,
    required SecureKey key,
    Uint8List? additionalData,
  }) => inner.encrypt(
    message: message,
    nonce: nonce,
    key: key,
    additionalData: additionalData,
  );
  @override
  Uint8List decrypt({
    required Uint8List cipherText,
    required Uint8List nonce,
    required SecureKey key,
    Uint8List? additionalData,
  }) {
    final plain = inner.decrypt(
      cipherText: cipherText,
      nonce: nonce,
      key: key,
      additionalData: additionalData,
    );
    if (!malformed) return plain;
    final changed = Uint8List.fromList([...plain, 0]);
    plain.fillRange(0, plain.length, 0);
    captured = changed;
    return changed;
  }

  @override
  dynamic noSuchMethod(Invocation value) =>
      throw UnsupportedError('Unexpected generated AEAD call');
}

final class ObservedCrypto implements CryptoSumo {
  ObservedCrypto(this.inner)
    : kdf = ObservedKdf(inner.kdf),
      aead = ObservedAead(inner.aeadXChaCha20Poly1305IETF);
  final CryptoSumo inner;
  @override
  final ObservedKdf kdf;
  final ObservedAead aead;
  @override
  GenericHash get genericHash => inner.genericHash;
  @override
  Aead get aeadXChaCha20Poly1305IETF => aead;
  @override
  dynamic noSuchMethod(Invocation value) =>
      throw UnsupportedError('Unexpected generated crypto call');
}

final class ObservedSodium implements SodiumSumo {
  ObservedSodium(this.inner) : crypto = ObservedCrypto(inner.crypto);
  final SodiumSumo inner;
  bool observeCopies = false;
  @override
  final ObservedCrypto crypto;
  @override
  Randombytes get randombytes => inner.randombytes;
  @override
  bool memcmp(Uint8List a, Uint8List b) => inner.memcmp(a, b);
  @override
  SecureKey secureCopy(Uint8List bytes) {
    final key = inner.secureCopy(bytes);
    if (!observeCopies) return key;
    final observed = ObservedKey(key, () => crypto.kdf.failClose);
    crypto.kdf.created.add(observed);
    return observed;
  }

  @override
  dynamic noSuchMethod(Invocation value) =>
      throw UnsupportedError('Unexpected generated Sodium call');
}

final class LateChangedSource implements ExperimentalCiphertextSource {
  LateChangedSource(this.inner, this.payloads);
  final ExperimentalCiphertextSource inner;
  final Set<String> payloads;
  final counts = <String, int>{};
  @override
  void Function()? onRevoked;
  @override
  Future<Uint8List?> readHead() => inner.readHead();
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    final key = id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    if (payloads.contains(key)) counts[key] = (counts[key] ?? 0) + 1;
    await for (final bytes in inner.readObject(id)) {
      final copy = Uint8List.fromList(bytes);
      if ((counts[key] ?? 0) > 1) copy[copy.length - 1] ^= 1;
      yield copy;
    }
  }
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root, content, wrong;
  late ExperimentalWalletCatalogSession keys;
  late ExperimentalRetainedPayloadVerifier verifier;
  late Uint8List cipher, digest;
  var reads = 0, counter = 0, active = true;
  Completer<void>? entered, release;
  ObservedSodium? observed;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  Stream<Uint8List> read(Uint8List _) async* {
    reads++;
    entered?.complete();
    await release?.future;
    if (observed != null)
      expect(observed!.crypto.kdf.created.every((k) => k.disposed), isTrue);
    yield Uint8List.fromList(cipher);
  }

  ExperimentalRetainedPayloadVerifier make({
    SodiumSumo? backend,
    Stream<Uint8List> Function(Uint8List)? source,
    Uint8List? vault,
  }) => ExperimentalRetainedPayloadVerifier(
    sodium: backend ?? sodium,
    vaultId: vault ?? id(1),
    readCiphertext: source ?? read,
    checkActive: () {
      if (!active) throw StateError('Generated revocation');
    },
  );
  Future<Uint8List> encrypt(int document, int payload) async {
    final bytes = BytesBuilder();
    await for (final part in ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: content,
      context: ExperimentalPayloadContext(
        vaultId: id(1),
        documentId: id(document),
        payloadId: id(payload),
      ),
      plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
      checkActive: () {},
    )) {
      bytes.add(part);
    }
    return bytes.takeBytes();
  }

  ExperimentalOpenedCatalog open({
    ExperimentalWalletCatalogSession? session,
    int doc = 2,
    int payload = 3,
    SecureKey? key,
    Uint8List? expectedDigest,
    int? length,
  }) {
    final owner = session ?? keys, n = counter++;
    final sealed = owner.seal(
      snapshotId: id(10000 + n),
      catalogId: id(20000 + n),
      documents: [
        ExperimentalCatalogDocument(
          documentId: id(doc),
          name: 'Generated',
          kind: ExperimentalDocumentKind.custom,
          createdAtUtc: DateTime.utc(2026),
          personIds: {'self'},
          assets: [
            ExperimentalCatalogAsset(
              payloadId: id(payload),
              ciphertextBytes: length ?? cipher.length,
              digest: expectedDigest ?? digest,
              contentKey: key ?? content,
            ),
          ],
        ),
      ],
    );
    return owner.openCatalog(owner.openHead(sealed.head), sealed.catalog);
  }

  setUp(() async {
    root = sodium.secureRandom(32);
    content = sodium.secureRandom(32);
    wrong = sodium.secureRandom(32);
    reads = counter = 0;
    active = true;
    entered = release = null;
    observed = null;
    cipher = await encrypt(2, 3);
    digest = sodium.crypto.genericHash.call(message: cipher, outLen: 32);
    keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    verifier = make();
  });
  tearDown(() {
    observed?.crypto.kdf.failClose = false;
    verifier.close();
    keys.close();
    root.dispose();
    content.dispose();
    wrong.dispose();
  });
  test(
    'independently wrapped same key/context verifies payload only once',
    () async {
      await verifier.verifyCatalog(keys, open());
      await verifier.verifyCatalog(keys, open());
      expect(reads, 1);
    },
  );
  test(
    'normal publication verification still reads every requested payload',
    () async {
      final catalog = open();
      await verifier.verifyCatalog(keys, catalog);
      final proof = await keys.verifyAll(
        catalog,
        readCiphertext: read,
        createQuarantine: Sink.new,
      );
      expect(proof, isA<ExperimentalVerifiedCatalog>());
      expect(reads, 2);
    },
  );
  test(
    'normal selected plaintext verification never reuses retained-only result',
    () async {
      final catalog = open();
      await verifier.verifyCatalog(keys, catalog);
      await keys.verifyAsset(
        catalog,
        documentId: id(2),
        payloadId: id(3),
        readCiphertext: read,
        createQuarantine: Sink.new,
      );
      expect(reads, 2);
    },
  );
  test(
    'different content key with identical IDs length digest cannot hit cache',
    () async {
      await verifier.verifyCatalog(keys, open());
      await expectLater(
        verifier.verifyCatalog(keys, open(key: wrong)),
        throwsA(anything),
      );
      expect(reads, 2);
    },
  );
  test(
    'different document context cannot reuse valid substituted ciphertext',
    () async {
      await verifier.verifyCatalog(keys, open());
      await expectLater(
        verifier.verifyCatalog(keys, open(doc: 9)),
        throwsA(anything),
      );
      expect(reads, 2);
    },
  );
  test(
    'different payload context cannot reuse valid substituted ciphertext',
    () async {
      await verifier.verifyCatalog(keys, open());
      await expectLater(
        verifier.verifyCatalog(keys, open(payload: 9)),
        throwsA(anything),
      );
      expect(reads, 2);
    },
  );
  test(
    'digest and ciphertext length are each mandatory proof bindings',
    () async {
      await verifier.verifyCatalog(keys, open());
      final changed = Uint8List.fromList(digest)..[0] ^= 1;
      await expectLater(
        verifier.verifyCatalog(keys, open(expectedDigest: changed)),
        throwsFormatException,
      );
      expect(reads, 2);
      verifier.close();
      verifier = make();
      await verifier.verifyCatalog(keys, open());
      await expectLater(
        verifier.verifyCatalog(keys, open(length: cipher.length + 1)),
        throwsFormatException,
      );
      expect(reads, 4);
    },
  );
  test(
    'foreign vault and foreign catalog owner reject before any cached reuse',
    () async {
      final catalog = open();
      await verifier.verifyCatalog(keys, catalog);
      final foreign = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(9),
      );
      try {
        await expectLater(
          verifier.verifyCatalog(foreign, open(session: foreign)),
          throwsStateError,
        );
        await expectLater(
          verifier.verifyCatalog(foreign, catalog),
          throwsStateError,
        );
        expect(reads, 1);
      } finally {
        foreign.close();
      }
    },
  );
  test(
    'closed key session and closed verifier cannot use cached success',
    () async {
      final catalog = open();
      await verifier.verifyCatalog(keys, catalog);
      keys.close();
      await expectLater(
        verifier.verifyCatalog(keys, catalog),
        throwsStateError,
      );
      verifier.close();
      await expectLater(
        verifier.verifyCatalog(keys, catalog),
        throwsStateError,
      );
      expect(reads, 1);
    },
  );
  test(
    'new immutable source gets its own empty cache and detects tampering',
    () async {
      final catalog = open();
      await verifier.verifyCatalog(keys, catalog);
      var otherReads = 0;
      Stream<Uint8List> other(Uint8List _) async* {
        otherReads++;
        yield Uint8List.fromList(cipher)..[cipher.length - 1] ^= 1;
      }

      final independent = make(source: other);
      try {
        await expectLater(
          independent.verifyCatalog(keys, catalog),
          throwsA(anything),
        );
        expect(otherReads, 1);
        expect(reads, 1);
      } finally {
        independent.close();
      }
    },
  );
  test(
    'held source revocation rejects late bytes without caching success',
    () async {
      entered = Completer<void>();
      release = Completer<void>();
      final catalog = open();
      final future = verifier.verifyCatalog(keys, catalog),
          rejected = expectLater(future, throwsStateError);
      await entered!.future;
      verifier.close();
      release!.complete();
      await rejected;
      verifier = make();
      entered = null;
      await verifier.verifyCatalog(keys, catalog);
      expect(reads, 2);
    },
  );
  test(
    'external scope revocation rejects even a previously verified cache hit',
    () async {
      final catalog = open();
      await verifier.verifyCatalog(keys, catalog);
      active = false;
      await expectLater(
        verifier.verifyCatalog(keys, catalog),
        throwsStateError,
      );
      expect(reads, 1);
    },
  );
  test(
    'overlapping requests reject without disturbing the owned verification',
    () async {
      entered = Completer<void>();
      release = Completer<void>();
      final catalog = open();
      final future = verifier.verifyCatalog(keys, catalog);
      await entered!.future;
      await expectLater(
        verifier.verifyCatalog(keys, catalog),
        throwsStateError,
      );
      release!.complete();
      await future;
      expect(reads, 1);
    },
  );
  test('derived proof keys close before any await and on cache hits', () async {
    verifier.close();
    observed = ObservedSodium(sodium);
    verifier = make(backend: observed);
    await verifier.verifyCatalog(keys, open());
    await verifier.verifyCatalog(keys, open());
    expect(reads, 1);
    expect(observed!.crypto.kdf.created, hasLength(2));
    expect(observed!.crypto.kdf.created.every((k) => k.disposed), isTrue);
  });
  test('failed transient disposal retains exact owner and forbids further verification', () async {
    verifier.close();
    observed = ObservedSodium(sodium);
    observed!.crypto.kdf.failClose = true;
    verifier = make(backend: observed);
    final catalog = open();
    await expectLater(verifier.verifyCatalog(keys, catalog), throwsStateError);
    expect(reads, 0);
    expect(observed!.crypto.kdf.created.single.disposed, isFalse);
    expect(verifier.close, throwsStateError);
    await expectLater(verifier.verifyCatalog(keys, catalog), throwsStateError);
    expect(observed!.crypto.kdf.created, hasLength(1));
    observed!.crypto.kdf.failClose = false;
    verifier.close();
    expect(observed!.crypto.kdf.created.single.disposed, isTrue);
  });
  test(
    'truncated source fails and cannot seed or reuse any later proof',
    () async {
      cipher = Uint8List.fromList(cipher.sublist(0, cipher.length - 1));
      final catalog = open(length: cipher.length + 1);
      await expectLater(
        verifier.verifyCatalog(keys, catalog),
        throwsA(anything),
      );
      await expectLater(
        verifier.verifyCatalog(keys, catalog),
        throwsStateError,
      );
      expect(reads, 1);
    },
  );
  test(
    'full retained walk verifies each unique current and deleted payload once',
    () async {
      final fixture = Fixture();
      await fixture.build(sodium);
      String hex(Uint8List bytes) =>
          bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final recovered = ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: fixture.recovery,
        expectedVaultId: id(1),
        expectedEnvelopeId: id(9),
        encoded: fixture.store.files[hex(id(9))]!,
      );
      try {
        fixture.store.reads.clear();
        final cut = await verifyExperimentalRetainedHistory(
          sodium: sodium,
          rootKey: recovered,
          vaultId: id(1),
          head: fixture.head,
          readObject: fixture.store.readObject,
          checkActive: () {},
          registerKeyRevocation: (_) {},
        );
        final payloads = cut.payloads.map((entry) => hex(entry.id)).toSet();
        expect(cut.snapshots, hasLength(7));
        expect(payloads, hasLength(2));
        expect(fixture.store.reads.where(payloads.contains), hasLength(2));
        var references = 0;
        for (final snapshot in cut.snapshots) {
          final session = ExperimentalWalletCatalogSession.open(
            sodium: sodium,
            rootKey: recovered,
            vaultId: id(1),
          );
          try {
            final opened = session.openCatalog(
              session.openHead(snapshot.head),
              snapshot.catalog,
            );
            references += session
                .documents(opened)
                .fold<int>(0, (n, doc) => n + doc.assets.length);
          } finally {
            session.close();
          }
        }
        expect(references, 7);
      } finally {
        recovered.dispose();
        fixture.recovery.dispose();
      }
    },
  );
  test(
    'proof count is bounded at inventory capacity before extra read',
    () async {
      final count = ExperimentalBackupInventory.maxEntries - 1,
          files = <String, Uint8List>{};
      String hex(Uint8List bytes) =>
          bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      for (var n = 0; n < count; n++) {
        files[hex(id(5000 + n))] = await encrypt(1000 + n, 5000 + n);
      }
      var actualReads = 0;
      Stream<Uint8List> boundedRead(Uint8List payload) async* {
        actualReads++;
        yield files[hex(payload)]!;
      }

      verifier.close();
      verifier = make(source: boundedRead);
      for (var start = 0; start < count; start += 128) {
        final end = (start + 128).clamp(0, count),
            documents = <ExperimentalCatalogDocument>[];
        for (var n = start; n < end; n++) {
          final bytes = files[hex(id(5000 + n))]!;
          documents.add(
            ExperimentalCatalogDocument(
              documentId: id(1000 + n),
              name: 'Generated$n',
              kind: ExperimentalDocumentKind.custom,
              createdAtUtc: DateTime.utc(2026),
              personIds: {'self'},
              assets: [
                ExperimentalCatalogAsset(
                  payloadId: id(5000 + n),
                  ciphertextBytes: bytes.length,
                  digest: sodium.crypto.genericHash.call(
                    message: bytes,
                    outLen: 32,
                  ),
                  contentKey: content,
                ),
              ],
            ),
          );
        }
        final sealed = keys.seal(
          snapshotId: id(20000 + start),
          catalogId: id(30000 + start),
          documents: documents,
        );
        final opened = keys.openCatalog(
          keys.openHead(sealed.head),
          sealed.catalog,
        );
        if (end == count)
          await expectLater(
            verifier.verifyCatalog(keys, opened),
            throwsFormatException,
          );
        else
          await verifier.verifyCatalog(keys, opened);
        keys.close();
        keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
        );
      }
      expect(actualReads, ExperimentalBackupInventory.maxEntries - 2);
    },
  );
  test(
    'history walker keeps failed transient cleanup revoker reachable',
    () async {
      final fixture = Fixture();
      await fixture.build(sodium);
      String hex(Uint8List bytes) =>
          bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final recovered = ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: fixture.recovery,
        expectedVaultId: id(1),
        expectedEnvelopeId: id(9),
        encoded: fixture.store.files[hex(id(9))]!,
      );
      final backend = ObservedSodium(sodium);
      backend.crypto.kdf.failClose = true;
      void Function()? retained;
      try {
        await expectLater(
          verifyExperimentalRetainedHistory(
            sodium: backend,
            rootKey: recovered,
            vaultId: id(1),
            head: fixture.head,
            readObject: fixture.store.readObject,
            checkActive: () {},
            registerKeyRevocation: (callback) => retained = callback,
          ),
          throwsStateError,
        );
        expect(retained, isNotNull);
        expect(backend.crypto.kdf.created.single.disposed, isFalse);
        expect(retained, throwsStateError);
        backend.crypto.kdf.failClose = false;
        retained!();
        expect(backend.crypto.kdf.created.single.disposed, isTrue);
      } finally {
        backend.crypto.kdf.failClose = false;
        retained?.call();
        recovered.dispose();
        fixture.recovery.dispose();
      }
    },
  );
  test(
    'late changed source cannot publish restore even after cached preflight',
    () async {
      final fixture = Fixture();
      await fixture.build(sodium);
      final port = FreshPort();
      String hex(Uint8List bytes) =>
          bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final recovered = ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: fixture.recovery,
        expectedVaultId: id(1),
        expectedEnvelopeId: id(9),
        encoded: fixture.store.files[hex(id(9))]!,
      );
      final source = LateChangedSource(fixture.source, {
            hex(fixture.currentPayload),
            hex(fixture.deletedPayload),
          }),
          before = Map.of(fixture.store.files);
      try {
        final archive = writeExperimentalRetainedArchive(
          sodium: sodium,
          rootKey: recovered,
          vaultId: id(1),
          store: source,
          reviewedHead: fixture.head,
          recoveryKey: fixture.recovery,
          envelopeId: id(9),
          recoveryEnvelope: fixture.store.files[hex(id(9))]!,
          registerKeyRevocation: (_) {},
        );
        await expectLater(
          restoreExperimentalDeviceEnrollment(
            sodium: sodium,
            port: port,
            recoveryKey: fixture.recovery,
            expectedVaultId: id(1),
            expectedSnapshotId: fixture.snapshot,
            expectedEnvelopeId: id(9),
            archive: archive,
            registerKeyRevocation: (_) {},
          ),
          throwsA(anything),
        );
        expect(source.counts.values.any((n) => n == 2), isTrue);
        expect(port.memory.record, isNull);
        expect(port.memory.data?.head, isNull);
        expect(fixture.store.files, before);
      } finally {
        recovered.dispose();
        fixture.recovery.dispose();
        port.memory.dispose();
      }
    },
  );
  test('catalog close revokes immediately attempts all handles and retries only failures', () async {
    keys.close();
    observed = ObservedSodium(sodium);
    observed!.crypto.kdf.observeAll = true;
    observed!.observeCopies = true;
    keys = ExperimentalWalletCatalogSession.open(
      sodium: observed!,
      rootKey: root,
      vaultId: id(1),
    );
    final catalog = open();
    expect(observed!.crypto.kdf.created, hasLength(3));
    final handles = observed!.crypto.kdf.created;
    handles.first.allowClose = true;
    observed!.crypto.kdf.failClose = true;
    expect(keys.close, throwsStateError);
    expect(() => keys.documents(catalog), throwsStateError);
    expect(handles.every((key) => key.closeAttempts == 1), isTrue);
    expect(handles.first.disposed, isTrue);
    expect(handles.skip(1).every((key) => !key.disposed), isTrue);
    observed!.crypto.kdf.failClose = false;
    keys.close();
    expect(
      handles.skip(1).every((key) => key.closeAttempts == 2 && key.disposed),
      isTrue,
    );
    keys.close();
    expect(handles.first.closeAttempts, 1);
    expect(handles.skip(1).every((key) => key.closeAttempts == 2), isTrue);
    expect(() => keys.documents(catalog), throwsStateError);
  });
  test('malformed catalog wipes plaintext and retains failed parser keys for retry', () {
    keys.close();
    observed = ObservedSodium(sodium);
    observed!.crypto.kdf.observeAll = true;
    observed!.observeCopies = true;
    keys = ExperimentalWalletCatalogSession.open(
      sodium: observed!,
      rootKey: root,
      vaultId: id(1),
    );
    final sealed = keys.seal(
      snapshotId: id(10),
      catalogId: id(11),
      documents: [
        ExperimentalCatalogDocument(
          documentId: id(2),
          name: 'Generated',
          kind: ExperimentalDocumentKind.custom,
          createdAtUtc: DateTime.utc(2026),
          personIds: {'self'},
          assets: [
            ExperimentalCatalogAsset(
              payloadId: id(3),
              ciphertextBytes: cipher.length,
              digest: digest,
              contentKey: content,
            ),
          ],
        ),
      ],
    );
    final selected = keys.openHead(sealed.head);
    observed!.crypto.aead.malformed = true;
    observed!.crypto.kdf.failClose = true;
    expect(() => keys.openCatalog(selected, sealed.catalog), throwsStateError);
    expect(observed!.crypto.aead.captured, isNotNull);
    expect(observed!.crypto.aead.captured, everyElement(0));
    expect(observed!.crypto.kdf.created, hasLength(3));
    expect(keys.checkActive, throwsStateError);
    observed!.crypto.kdf.failClose = false;
    keys.close();
    expect(observed!.crypto.kdf.created.every((key) => key.disposed), isTrue);
  });
}
