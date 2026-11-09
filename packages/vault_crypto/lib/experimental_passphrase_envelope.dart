/// Synthetic synchronous passphrase-envelope proof. NEVER use on the UI thread
/// or with real secrets. The format, password encoding, parameters, isolate or
/// worker behavior and lifecycle all require review and physical-device tests.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

final class ExperimentalPassphraseEnvelope {
  ExperimentalPassphraseEnvelope._();
  static const int idBytes = 16;
  static const int rootBytes = 32;
  static const int maxPasswordBytes = 1024;
  static const int memoryBytes = 64 * 1024 * 1024;
  static const int operations = 3;
  static const int _saltBytes = 16;
  static const int _nonceBytes = 24;
  static const int _tagBytes = 16;
  static const List<int> _domain = [
    0x44,
    0x53,
    0x50,
    0x45,
    1,
    1,
    1,
    1,
  ]; // DSPE, version/suite/purpose/KDF profile
  static const int _aadBytes = 8 + idBytes * 2 + _saltBytes + _nonceBytes;
  static const int encodedBytes = _aadBytes + rootBytes + _tagBytes;

  static void _validate(
    Uint8List password,
    Uint8List vaultId,
    Uint8List wrapperId,
  ) {
    if (password.isEmpty ||
        password.length > maxPasswordBytes ||
        vaultId.length != idBytes ||
        wrapperId.length != idBytes) {
      throw ArgumentError('Invalid password or identifier length');
    }
  }

  /// Byte-exact caller-provided password; callers own and clear their buffers.
  /// One fixed experimental KDF profile; unknown profiles must be rejected
  /// before running Argon2id to prevent attacker-controlled memory/CPU costs.
  static Uint8List wrap({
    required SodiumSumo sodium,
    required Uint8List password,
    required SecureKey rootKey,
    required Uint8List vaultId,
    required Uint8List wrapperId,
  }) {
    _validate(password, vaultId, wrapperId);
    if (rootKey.length != rootBytes)
      throw ArgumentError('Invalid root key length');
    final aad = Uint8List(_aadBytes);
    aad.setRange(0, 8, _domain);
    aad.setRange(8, 24, vaultId);
    aad.setRange(24, 40, wrapperId);
    final salt = sodium.randombytes.buf(_saltBytes);
    final nonce = sodium.randombytes.buf(_nonceBytes);
    aad.setRange(40, 56, salt);
    aad.setRange(56, _aadBytes, nonce);
    final passwordCopy = Uint8List.fromList(password);
    SecureKey? wrappingKey;
    try {
      wrappingKey = sodium.crypto.pwhash.callRaw(
        outLen: rootBytes,
        password: Int8List.view(passwordCopy.buffer),
        salt: salt,
        opsLimit: operations,
        memLimit: memoryBytes,
        alg: CryptoPwhashAlgorithm.argon2id13,
      );
      final cipher = rootKey.runUnlockedSync(
        (root) => sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: root,
          nonce: nonce,
          key: wrappingKey!,
          additionalData: aad,
        ),
      );
      return Uint8List.fromList([...aad, ...cipher]);
    } finally {
      wrappingKey?.dispose();
      passwordCopy.fillRange(0, passwordCopy.length, 0);
    }
  }

  /// The expected vault/wrapper identities must come from a trusted source.
  /// A failed authentication returns no root key. Caller owns the result.
  static SecureKey unwrap({
    required SodiumSumo sodium,
    required Uint8List password,
    required Uint8List expectedVaultId,
    required Uint8List expectedWrapperId,
    required Uint8List encoded,
  }) {
    _validate(password, expectedVaultId, expectedWrapperId);
    if (encoded.length != encodedBytes)
      throw const FormatException('Invalid envelope length');
    for (var i = 0; i < _domain.length; i++) {
      if (encoded[i] != _domain[i])
        throw const FormatException('Unsupported envelope or KDF profile');
    }
    if (!sodium.memcmp(
          Uint8List.sublistView(encoded, 8, 24),
          expectedVaultId,
        ) ||
        !sodium.memcmp(
          Uint8List.sublistView(encoded, 24, 40),
          expectedWrapperId,
        )) {
      throw const FormatException('Envelope identity mismatch');
    }
    final aad = Uint8List.sublistView(encoded, 0, _aadBytes);
    final salt = Uint8List.sublistView(encoded, 40, 56);
    final nonce = Uint8List.sublistView(encoded, 56, _aadBytes);
    final cipher = Uint8List.sublistView(encoded, _aadBytes);
    final passwordCopy = Uint8List.fromList(password);
    SecureKey? wrappingKey;
    Uint8List? plaintext;
    try {
      wrappingKey = sodium.crypto.pwhash.callRaw(
        outLen: rootBytes,
        password: Int8List.view(passwordCopy.buffer),
        salt: salt,
        opsLimit: operations,
        memLimit: memoryBytes,
        alg: CryptoPwhashAlgorithm.argon2id13,
      );
      plaintext = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: cipher,
        nonce: nonce,
        key: wrappingKey,
        additionalData: aad,
      );
      if (plaintext.length != rootBytes)
        throw const FormatException('Invalid root length');
      return sodium.secureCopy(plaintext);
    } finally {
      wrappingKey?.dispose();
      passwordCopy.fillRange(0, passwordCopy.length, 0);
      plaintext?.fillRange(0, plaintext.length, 0);
    }
  }
}
