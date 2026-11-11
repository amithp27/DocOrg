/// Synthetic recovery-envelope experiment; never use for real vault material.
///
/// The candidate format, independent recovery-secret handling, user-facing
/// kit, storage, authenticated archive inventory and lifecycle are unreviewed.
/// Managed-runtime and native intermediate buffers cannot be guaranteed erased on
/// managed runtimes. This proof is not an admitted backup or migration format.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

final class ExperimentalRecoveryEnvelope {
  ExperimentalRecoveryEnvelope._();

  static const int idBytes = 16;
  static const int rootBytes = 32;
  static const int _prefixBytes = 7; // magic, version, suite, purpose
  static const int _nonceBytes = 24;
  static const int _tagBytes = 16;
  static const int _aadBytes = _prefixBytes + idBytes * 2 + _nonceBytes;
  static const int encodedBytes = _aadBytes + rootBytes + _tagBytes;
  static const List<int> _domain = [0x44, 0x53, 0x52, 0x45, 1, 1, 1]; // DSRE v1

  /// Bounded UNAUTHENTICATED context only. Recovery still requires the exact
  /// trusted kit and successful unwrap/inventory/catalog verification.
  static ({Uint8List vaultId, Uint8List envelopeId}) inspect(
    Uint8List encoded,
  ) {
    if (encoded.length != encodedBytes)
      throw const FormatException('Envelope bounds');
    for (var i = 0; i < _domain.length; i++) {
      if (encoded[i] != _domain[i])
        throw const FormatException('Unsupported envelope');
    }
    return (
      vaultId: Uint8List.fromList(encoded.sublist(7, 23)),
      envelopeId: Uint8List.fromList(encoded.sublist(23, 39)),
    );
  }

  static void _validateInputs(
    SecureKey recoveryKey,
    Uint8List vaultId,
    Uint8List envelopeId,
  ) {
    if (recoveryKey.length != rootBytes ||
        vaultId.length != idBytes ||
        envelopeId.length != idBytes) {
      throw ArgumentError('Invalid key or identifier length');
    }
  }

  /// Synthetic key material only. IDs must be unique, randomly generated,
  /// and the independent recovery key must not be the root key. Callers own
  /// and must dispose both keys. Values and policies are not production-frozen.
  static Uint8List wrap({
    required SodiumSumo sodium,
    required SecureKey recoveryKey,
    required SecureKey rootKey,
    required Uint8List vaultId,
    required Uint8List envelopeId,
  }) {
    _validateInputs(recoveryKey, vaultId, envelopeId);
    if (rootKey.length != rootBytes)
      throw ArgumentError('Invalid root key length');
    final aad = Uint8List(_aadBytes);
    aad.setRange(0, _prefixBytes, _domain);
    aad.setRange(_prefixBytes, _prefixBytes + idBytes, vaultId);
    aad.setRange(
      _prefixBytes + idBytes,
      _prefixBytes + idBytes * 2,
      envelopeId,
    );
    final nonce = sodium.randombytes.buf(_nonceBytes);
    aad.setRange(_aadBytes - _nonceBytes, _aadBytes, nonce);
    if (identical(rootKey, recoveryKey)) {
      throw ArgumentError('Recovery key must differ from the root key');
    }
    final identicalBytes = rootKey.runUnlockedSync(
      (root) => recoveryKey.runUnlockedSync(
        (recovery) => sodium.memcmp(root, recovery),
      ),
    );
    if (identicalBytes)
      throw ArgumentError('Recovery key must differ from the root key');
    final cipher = rootKey.runUnlockedSync(
      (root) => sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: root,
        nonce: nonce,
        key: recoveryKey,
        additionalData: aad,
      ),
    );
    return Uint8List.fromList([...aad, ...cipher]);
  }

  /// Expected IDs come from the user's trusted recovery kit, not from the
  /// supplied envelope alone. The returned secure key belongs to the caller.
  static SecureKey unwrap({
    required SodiumSumo sodium,
    required SecureKey recoveryKey,
    required Uint8List expectedVaultId,
    required Uint8List expectedEnvelopeId,
    required Uint8List encoded,
  }) {
    _validateInputs(recoveryKey, expectedVaultId, expectedEnvelopeId);
    if (encoded.length != encodedBytes)
      throw const FormatException('Invalid envelope length');
    for (var i = 0; i < _domain.length; i++) {
      if (encoded[i] != _domain[i])
        throw const FormatException('Unsupported envelope');
    }
    final vaultId = Uint8List.sublistView(
      encoded,
      _prefixBytes,
      _prefixBytes + idBytes,
    );
    final envelopeId = Uint8List.sublistView(
      encoded,
      _prefixBytes + idBytes,
      _prefixBytes + idBytes * 2,
    );
    if (!sodium.memcmp(vaultId, expectedVaultId) ||
        !sodium.memcmp(envelopeId, expectedEnvelopeId)) {
      throw const FormatException('Envelope identity mismatch');
    }
    final aad = Uint8List.sublistView(encoded, 0, _aadBytes);
    final nonce = Uint8List.sublistView(
      encoded,
      _aadBytes - _nonceBytes,
      _aadBytes,
    );
    final ciphertext = Uint8List.sublistView(encoded, _aadBytes);
    final plaintext = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: ciphertext,
      nonce: nonce,
      key: recoveryKey,
      additionalData: aad,
    );
    try {
      if (plaintext.length != rootBytes)
        throw const FormatException('Invalid decrypted root size');
      return sodium.secureCopy(plaintext);
    } finally {
      plaintext.fillRange(0, plaintext.length, 0);
    }
  }
}
