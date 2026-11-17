import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_paged_manifest.dart';
import 'package:vault_crypto/experimental_paged_manifest_cipher.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_verified_stream_replay_test.dart' show FaultKey;

Uint8List id(int n) => Uint8List(16)..[15] = n;

final class _FaultKdf implements Kdf {
  _FaultKdf(this.inner, {this.failDerive = false, this.failDispose = false});
  final Kdf inner;
  final bool failDerive, failDispose;
  final keys = <FaultKey>[];
  @override
  SecureKey deriveFromKey({
    required SecureKey masterKey,
    required String context,
    required BigInt subkeyId,
    required int subkeyLen,
  }) {
    if (failDerive && keys.isNotEmpty)
      throw StateError('Synthetic derivation failure');
    final key = FaultKey(
      inner.deriveFromKey(
        masterKey: masterKey,
        context: context,
        subkeyId: subkeyId,
        subkeyLen: subkeyLen,
      ),
    )..failClose = failDispose;
    keys.add(key);
    return key;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected KDF operation');
}

final class _FaultCrypto implements CryptoSumo {
  _FaultCrypto(this.kdf);
  @override
  final Kdf kdf;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected crypto operation');
}

final class _FaultSodium implements SodiumSumo {
  _FaultSodium(Kdf kdf) : crypto = _FaultCrypto(kdf);
  @override
  final CryptoSumo crypto;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected SDK operation');
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late ExperimentalPagedManifestCipher cipher;
  late ExperimentalPagedManifest manifest;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    cipher = ExperimentalPagedManifestCipher.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    manifest = ExperimentalPagedManifest.root(
      snapshotId: id(2),
      createdAtUtc: DateTime.utc(2026, 11, 17),
      recordCount: 0,
      references: [],
    );
  });
  tearDown(() {
    cipher.close();
    root.dispose();
  });

  test('head2 roundtrip binds root and snapshot without proving closure', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    final bytes = cipher.sealHead(sealed);
    expect(bytes.length, 129);
    expect(bytes.take(21), [0x44, 0x53, 0x57, 0x48, 2, ...id(1)]);
    final head = cipher.openHead(bytes);
    expect(head.snapshotId, id(2));
    expect(head.objectId, id(3));
    expect(head.ciphertextBytes, sealed.ciphertext.length);
    expect(head.digest, sealed.digest);
    expect(
      cipher.openRoot(head: head, ciphertext: sealed.ciphertext).encode(),
      manifest.encode(),
    );
    expect(cipher.sealHead(sealed), isNot(bytes));
  });

  test('copied proof fields cannot alter authenticated root identity', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    final head = cipher.openHead(cipher.sealHead(sealed));
    head.encoded.fillRange(0, 129, 0);
    head.snapshotId.fillRange(0, 16, 0);
    head.objectId.fillRange(0, 16, 0);
    head.digest.fillRange(0, 32, 0);
    expect(
      cipher.openRoot(head: head, ciphertext: sealed.ciphertext).snapshotId,
      id(2),
    );
  });

  test(
    'foreign sealed roots and proofs are session bound even with equal keys',
    () {
      final other = ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        final sealed = cipher.seal(objectId: id(3), manifest: manifest);
        final bytes = cipher.sealHead(sealed);
        final head = cipher.openHead(bytes);
        expect(() => other.sealHead(sealed), throwsArgumentError);
        expect(
          () => other.openRoot(head: head, ciphertext: sealed.ciphertext),
          throwsArgumentError,
        );
        expect(
          other
              .openRoot(
                head: other.openHead(bytes),
                ciphertext: sealed.ciphertext,
              )
              .snapshotId,
          id(2),
        );
      } finally {
        other.close();
      }
    },
  );

  test('different valid ciphertext cannot replace the referenced root', () {
    final a = cipher.seal(objectId: id(3), manifest: manifest);
    final b = cipher.seal(objectId: id(3), manifest: manifest);
    final head = cipher.openHead(cipher.sealHead(a));
    expect(
      () => cipher.openRoot(head: head, ciphertext: b.ciphertext),
      throwsFormatException,
    );
  });

  test('a branch cannot become a head root', () {
    final branch = ExperimentalPagedManifest.branch(
      recordCount: 1,
      references: [
        ExperimentalPagedReference(
          kind: ExperimentalPagedObjectKind.records,
          objectId: id(5),
          ciphertextBytes: 100,
          digest: Uint8List(32),
          recordCount: 1,
          firstRecordId: id(6),
          lastRecordId: id(6),
        ),
      ],
    );
    expect(
      () => cipher.sealHead(cipher.seal(objectId: id(3), manifest: branch)),
      throwsArgumentError,
    );
  });

  test('authenticated head and root must describe the same snapshot', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    final head = cipher.sealHead(sealed);
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: ExperimentalPagedManifestCipher.headKdfContext,
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    final plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(head, 45),
      nonce: Uint8List.sublistView(head, 21, 45),
      key: key,
      additionalData: Uint8List.sublistView(head, 0, 45),
    );
    try {
      plain.setRange(0, 16, id(4));
      final nonce = sodium.randombytes.buf(24);
      final header = Uint8List.fromList([...head.take(21), ...nonce]);
      final changed = Uint8List.fromList([
        ...header,
        ...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: plain,
          nonce: nonce,
          key: key,
          additionalData: header,
        ),
      ]);
      final proof = cipher.openHead(changed);
      expect(
        () => cipher.openRoot(head: proof, ciphertext: sealed.ciphertext),
        throwsFormatException,
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
      key.dispose();
    }
  });

  test('closing revokes previously authenticated proofs', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    final head = cipher.openHead(cipher.sealHead(sealed));
    cipher.close();
    expect(
      () => cipher.openRoot(head: head, ciphertext: sealed.ciphertext),
      throwsStateError,
    );
  });

  test(
    'head tampering, truncation, wrong context and wrong key fail closed',
    () {
      final bytes = cipher.sealHead(
        cipher.seal(objectId: id(3), manifest: manifest),
      );
      for (final at in [0, 4, 5, 21, 44, 45, 128]) {
        final changed = Uint8List.fromList(bytes)..[at] ^= 1;
        expect(() => cipher.openHead(changed), throwsA(anything));
      }
      expect(() => cipher.openHead(Uint8List(128)), throwsFormatException);
      final key = sodium.secureRandom(32);
      final other = ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: key,
        vaultId: id(1),
      );
      try {
        expect(() => other.openHead(bytes), throwsA(anything));
      } finally {
        other.close();
        key.dispose();
      }
    },
  );

  test('legacy reader refuses real head2 bytes without modifying them', () {
    final bytes = cipher.sealHead(
      cipher.seal(objectId: id(3), manifest: manifest),
    );
    final before = Uint8List.fromList(bytes);
    final legacy = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      expect(() => legacy.openHead(bytes), throwsA(anything));
    } finally {
      legacy.close();
    }
    expect(bytes, before);
  });

  test(
    'independent fixed BLAKE2b head-purpose key decrypts candidate output',
    () {
      const hex =
          '5398944e6afba9ea65dfa01aecbaf2e24a1ad3ae9833e1b4c424807d46e185b1';
      final key = sodium.secureCopy(
        Uint8List.fromList(List.generate(32, (i) => i)),
      );
      final expected = sodium.secureCopy(
        Uint8List.fromList([
          for (var at = 0; at < hex.length; at += 2)
            int.parse(hex.substring(at, at + 2), radix: 16),
        ]),
      );
      final session = ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: key,
        vaultId: id(1),
      );
      try {
        final sealed = session.seal(objectId: id(3), manifest: manifest);
        final bytes = session.sealHead(sealed);
        final plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
          cipherText: Uint8List.sublistView(bytes, 45),
          nonce: Uint8List.sublistView(bytes, 21, 45),
          key: expected,
          additionalData: Uint8List.sublistView(bytes, 0, 45),
        );
        try {
          expect(plain.sublist(0, 16), id(2));
          expect(plain.sublist(16, 32), id(3));
          expect(
            ByteData.sublistView(plain).getUint32(32, Endian.big),
            sealed.ciphertext.length,
          );
          expect(plain.sublist(36), sealed.digest);
        } finally {
          plain.fillRange(0, plain.length, 0);
        }
      } finally {
        session.close();
        expected.dispose();
        key.dispose();
      }
    },
  );

  test('close joins both failed disposals and retains exact retries', () {
    final kdf = _FaultKdf(sodium.crypto.kdf, failDispose: true);
    final session = ExperimentalPagedManifestCipher.open(
      sodium: _FaultSodium(kdf),
      rootKey: root,
      vaultId: id(1),
    );
    expect(session.close, throwsStateError);
    expect(kdf.keys.map((k) => k.closes), [1, 1]);
    expect(
      () => session.seal(objectId: id(3), manifest: manifest),
      throwsStateError,
    );
    for (final key in kdf.keys) key.failClose = false;
    session.close();
    session.close();
    expect(kdf.keys.map((k) => k.closes), [2, 2]);
  });

  test('failed second derivation disposes the first key', () {
    final kdf = _FaultKdf(sodium.crypto.kdf, failDerive: true);
    expect(
      () => ExperimentalPagedManifestCipher.open(
        sodium: _FaultSodium(kdf),
        rootKey: root,
        vaultId: id(1),
      ),
      throwsStateError,
    );
    expect(kdf.keys.single.closes, 1);
    expect(root.extractBytes().length, 32);
  });

  test('failed opening cleanup remains reachable for an exact retry', () {
    final kdf = _FaultKdf(
      sodium.crypto.kdf,
      failDerive: true,
      failDispose: true,
    );
    try {
      ExperimentalPagedManifestCipher.open(
        sodium: _FaultSodium(kdf),
        rootKey: root,
        vaultId: id(1),
      );
      fail('Expected retained cleanup');
    } on ExperimentalPagedOpeningCleanupRequired catch (error) {
      expect(kdf.keys.single.closes, 1);
      kdf.keys.single.failClose = false;
      error.retryClose();
      error.retryClose();
      expect(kdf.keys.single.closes, 2);
    }
  });
}
