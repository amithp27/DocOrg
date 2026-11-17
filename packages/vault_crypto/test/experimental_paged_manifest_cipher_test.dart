import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_paged_manifest.dart';
import 'package:vault_crypto/experimental_paged_manifest_cipher.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;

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

  ExperimentalPagedManifest read(
    ExperimentalSealedPagedManifest sealed, {
    Uint8List? bytes,
    Uint8List? digest,
    Uint8List? object,
    bool isRoot = true,
    int? length,
  }) => cipher.openManifest(
    objectId: object ?? id(3),
    isRoot: isRoot,
    ciphertextBytes: length ?? sealed.ciphertext.length,
    digest: digest ?? sealed.digest,
    ciphertext: bytes ?? sealed.ciphertext,
  );

  test(
    'canonical root roundtrip has a fixed domain header and fresh nonce',
    () {
      final a = cipher.seal(objectId: id(3), manifest: manifest);
      final b = cipher.seal(objectId: id(3), manifest: manifest);
      expect(a.ciphertext.take(38), [
        0x44,
        0x53,
        0x50,
        0x47,
        1,
        1,
        ...id(1),
        ...id(3),
      ]);
      expect(a.ciphertext.length, manifest.encode().length + 78);
      expect(a.ciphertext, isNot(b.ciphertext));
      expect(read(a).encode(), manifest.encode());
      expect(read(b).encode(), manifest.encode());
    },
  );

  test('returned ciphertext and digest cannot mutate the sealed object', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    sealed.ciphertext.fillRange(0, sealed.ciphertext.length, 0);
    sealed.digest.fillRange(0, 32, 0);
    expect(read(sealed).encode(), manifest.encode());
  });

  test('independent BLAKE2b vector pins the root derivation purpose', () {
    // Reproduced by tools/fixtures/paged_manifest_kdf_vector.py, using Python
    // hashlib rather than sodium's KDF API. Public synthetic key, never a vault.
    const vector =
        '9e49833ac75b7cf3d8e5b39a35eba527a58a998bb4b1fd05edcebb523ba96939';
    final source = sodium.secureCopy(
      Uint8List.fromList(List.generate(32, (i) => i)),
    );
    final expectedKey = sodium.secureCopy(
      Uint8List.fromList([
        for (var at = 0; at < vector.length; at += 2)
          int.parse(vector.substring(at, at + 2), radix: 16),
      ]),
    );
    final candidate = ExperimentalPagedManifestCipher.open(
      sodium: sodium,
      rootKey: source,
      vaultId: id(1),
    );
    try {
      final bytes = candidate
          .seal(objectId: id(3), manifest: manifest)
          .ciphertext;
      final plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: Uint8List.sublistView(bytes, 62),
        nonce: Uint8List.sublistView(bytes, 38, 62),
        key: expectedKey,
        additionalData: Uint8List.sublistView(bytes, 0, 62),
      );
      try {
        expect(plain, manifest.encode());
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    } finally {
      candidate.close();
      expectedKey.dispose();
      source.dispose();
    }
  });

  test('wrong root, vault, identity, kind, length and digest are refused', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    expect(() => read(sealed, object: id(4)), throwsFormatException);
    expect(() => read(sealed, isRoot: false), throwsFormatException);
    expect(
      () => read(sealed, length: sealed.ciphertext.length + 1),
      throwsFormatException,
    );
    expect(() => read(sealed, digest: Uint8List(32)), throwsFormatException);
    final otherKey = sodium.secureRandom(32);
    for (final other in [
      ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: otherKey,
        vaultId: id(1),
      ),
      ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(4),
      ),
    ]) {
      try {
        expect(
          () => other.openManifest(
            objectId: id(3),
            isRoot: true,
            ciphertextBytes: sealed.ciphertext.length,
            digest: sealed.digest,
            ciphertext: sealed.ciphertext,
          ),
          throwsA(anything),
        );
      } finally {
        other.close();
      }
    }
    otherKey.dispose();
  });

  test('recomputed unkeyed digest does not bypass AEAD after tampering', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    for (final at in [38, 61, 62, sealed.ciphertext.length - 1]) {
      final bytes = sealed.ciphertext..[at] ^= 1;
      final digest = sodium.crypto.genericHash.call(message: bytes, outLen: 32);
      expect(
        () => read(sealed, bytes: bytes, digest: digest),
        throwsA(anything),
      );
    }
  });

  test(
    'truncated, oversized, wrong version and trailing ciphertext are refused',
    () {
      final sealed = cipher.seal(objectId: id(3), manifest: manifest);
      for (final bytes in [
        Uint8List(0),
        Uint8List.sublistView(sealed.ciphertext, 0, 80),
        Uint8List.fromList([...sealed.ciphertext, 0]),
        Uint8List(ExperimentalPagedManifestCipher.maxCiphertextBytes + 1),
        sealed.ciphertext..[4] = 2,
      ]) {
        expect(
          () => read(sealed, bytes: bytes, length: bytes.length),
          throwsFormatException,
        );
      }
    },
  );

  test('branch roundtrip remains distinct from root context', () {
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
    final sealed = cipher.seal(objectId: id(3), manifest: branch);
    expect(read(sealed, isRoot: false).encode(), branch.encode());
    expect(() => read(sealed), throwsFormatException);
  });

  test('session borrows root and is unusable after repeated close', () {
    final sealed = cipher.seal(objectId: id(3), manifest: manifest);
    cipher.close();
    cipher.close();
    expect(() => read(sealed), throwsStateError);
    expect(
      () => cipher.seal(objectId: id(3), manifest: manifest),
      throwsStateError,
    );
    expect(root.extractBytes().length, 32);
  });

  test('invalid identities fail without taking ownership of caller root', () {
    expect(
      () => cipher.seal(objectId: Uint8List(16), manifest: manifest),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: root,
        vaultId: Uint8List(15),
      ),
      throwsArgumentError,
    );
    expect(root.extractBytes().length, 32);
  });

  test('legacy head reader refuses paged version without modifying bytes', () {
    final legacy = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    final head = Uint8List(129)..setRange(0, 5, [0x44, 0x53, 0x57, 0x48, 2]);
    final before = Uint8List.fromList(head);
    try {
      expect(() => legacy.openHead(head), throwsA(anything));
    } finally {
      legacy.close();
    }
    expect(head, before);
  });
}
