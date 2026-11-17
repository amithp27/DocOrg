/// Isolated paged-manifest encryption candidate; not wired into the wallet.
/// Authentication of one object is not proof of a complete snapshot/history.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_paged_manifest.dart';

Uint8List _id(Uint8List bytes) {
  if (bytes.length != 16 || bytes.every((v) => v == 0)) {
    throw ArgumentError('Invalid paged object identity');
  }
  return Uint8List.fromList(bytes);
}

/// Owns immutable ciphertext and its digest. This is not a commit capability.
final class ExperimentalSealedPagedManifest {
  ExperimentalSealedPagedManifest._(this._bytes, this._digest);
  final Uint8List _bytes, _digest;
  Uint8List get ciphertext => Uint8List.fromList(_bytes);
  Uint8List get digest => Uint8List.fromList(_digest);
}

/// Borrows a root only for derivation and owns one purpose-separated key.
/// The caller must close the session when its owning wallet is revoked.
final class ExperimentalPagedManifestCipher {
  ExperimentalPagedManifestCipher._(this._sodium, this._vault, this._key);

  static const headerBytes = 62;
  static const maxPlaintextBytes = 65536;
  static const maxCiphertextBytes = maxPlaintextBytes + headerBytes + 16;
  static const kdfContext = 'DSPAGE01';
  final SodiumSumo _sodium;
  final Uint8List _vault;
  final SecureKey _key;
  bool _closed = false, _disposed = false;

  static ExperimentalPagedManifestCipher open({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List vaultId,
  }) {
    final vault = _id(vaultId);
    if (rootKey.length != 32) throw ArgumentError('Invalid root key');
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: kdfContext,
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    return ExperimentalPagedManifestCipher._(sodium, vault, key);
  }

  void _checkActive() {
    if (_closed) throw StateError('Paged key session closed');
  }

  /// Revokes access immediately; a failed disposal can be retried by its owner.
  void close() {
    _closed = true;
    if (!_disposed) {
      _key.dispose();
      _disposed = true;
    }
  }

  ExperimentalSealedPagedManifest seal({
    required Uint8List objectId,
    required ExperimentalPagedManifest manifest,
  }) {
    _checkActive();
    final object = _id(objectId);
    final plain = manifest.encode();
    try {
      if (plain.length > maxPlaintextBytes) {
        throw ArgumentError('Paged manifest plaintext limit');
      }
      final nonce = _sodium.randombytes.buf(24);
      final header = Uint8List.fromList([
        0x44, 0x53, 0x50, 0x47, 1, // DSPG candidate version 1
        manifest.isRoot ? 1 : 2,
        ..._vault,
        ...object,
        ...nonce,
      ]);
      final cipher = _sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plain,
        nonce: nonce,
        key: _key,
        additionalData: header,
      );
      final bytes = Uint8List.fromList([...header, ...cipher]);
      return ExperimentalSealedPagedManifest._(
        bytes,
        _sodium.crypto.genericHash.call(message: bytes, outLen: 32),
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Expected identity, kind, length and digest must come from an authenticated
  /// parent/head, not an untrusted directory listing. This API does not establish
  /// that provenance or validate any descendant objects, records or payloads.
  ExperimentalPagedManifest openManifest({
    required Uint8List objectId,
    required bool isRoot,
    required int ciphertextBytes,
    required Uint8List digest,
    required Uint8List ciphertext,
  }) {
    _checkActive();
    final object = _id(objectId);
    if (digest.length != 32 ||
        ciphertext.length < headerBytes + 16 + 11 ||
        ciphertext.length > maxCiphertextBytes ||
        ciphertext.length != ciphertextBytes) {
      throw const FormatException('Paged object bounds');
    }
    // Copy only after the resource bound, before invoking cryptographic code.
    final encoded = Uint8List.fromList(ciphertext);
    final expected = [
      0x44,
      0x53,
      0x50,
      0x47,
      1,
      isRoot ? 1 : 2,
      ..._vault,
      ...object,
    ];
    for (var i = 0; i < expected.length; i++) {
      if (encoded[i] != expected[i]) {
        throw const FormatException('Paged object context');
      }
    }
    if (!_sodium.memcmp(
      digest,
      _sodium.crypto.genericHash.call(message: encoded, outLen: 32),
    )) {
      throw const FormatException('Paged object digest');
    }
    final header = Uint8List.sublistView(encoded, 0, headerBytes);
    final plain = _sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(encoded, headerBytes),
      nonce: Uint8List.sublistView(header, 38, headerBytes),
      key: _key,
      additionalData: header,
    );
    try {
      final manifest = ExperimentalPagedManifest.decode(plain);
      if (manifest.isRoot != isRoot) {
        throw const FormatException('Paged manifest kind');
      }
      return manifest;
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }
}
