/// Candidate password-protected recovery header; not yet a user backup format.
/// Run through one owned KDF job. Existing archives still require full validation.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

import 'experimental_passphrase_worker.dart';
import 'experimental_recovery_kit.dart';

/// Explicit user cancellation before archive IO/publication; never a success.
final class ExperimentalPasswordBackupCancelled implements Exception {
  @override
  String toString() => 'Password entry cancelled';
}

final class ExperimentalBackupPasswordRejected implements Exception {
  @override
  String toString() => 'Password incorrect or backup damaged';
}

/// Public routing only. Until password authentication succeeds, the hint is
/// untrusted text and must never drive filesystem, identity or write decisions.
final class ExperimentalPasswordBackupHint {
  const ExperimentalPasswordBackupHint(this.text, this.headerBytes);
  final String text;
  final int headerBytes;
}

final class ExperimentalPasswordBackupHeader {
  ExperimentalPasswordBackupHeader(this.sodium)
    : _worker = ExperimentalPassphraseWorker(sodium);

  final SodiumSumo sodium;
  final ExperimentalPassphraseWorker _worker;
  static Future<ExperimentalPasswordBackupHeader> create() async =>
      ExperimentalPasswordBackupHeader(await SodiumSumoInit.init());
  // Profile2 freezes Unicode17 NFC + UTF8, Argon2id13/64MiB/3passes.
  // Profile1 was an unshipped byte-exact experiment and is refused.
  static const _magic = [0x44, 0x53, 0x50, 0x42, 1, 1, 1, 2];
  static const maxHintBytes = 240;
  static const _fixed = 8 + 2 + 16 + 24;
  static const _cipherBytes = ExperimentalRecoveryKitCodec.encodedBytes + 16;
  static const maxEncodedBytes = _fixed + maxHintBytes + _cipherBytes;

  static const minimumPasswordCharacters = 15;
  static String _normalizedText(String password) {
    if (password.length > 4096)
      throw ArgumentError('Backup password input bounds');
    final raw = Uint8List.fromList(utf8.encode(password));
    try {
      if (utf8.decode(raw) != password)
        throw ArgumentError('Invalid backup password encoding');
      return unicode.nfc(password);
    } finally {
      raw.fillRange(0, raw.length, 0);
    }
  }

  static Uint8List _encodeText(String password, {required bool creating}) {
    final normalized = _normalizedText(password);
    final bytes = Uint8List.fromList(utf8.encode(normalized));
    if (bytes.isEmpty ||
        bytes.length > 1024 ||
        (creating && normalized.runes.length < minimumPasswordCharacters)) {
      bytes.fillRange(0, bytes.length, 0);
      throw ArgumentError('Backup password length bounds');
    }
    return bytes; // Owned; preserve case/spaces, canonical normalization only.
  }

  static Uint8List passwordBytes(String password) =>
      _encodeText(password, creating: true);
  static Uint8List passwordBytesForRestore(String password) =>
      _encodeText(password, creating: false);

  /// UI confirmation only; actual password authentication remains AEAD.
  static bool passwordsMatch(String first, String second) {
    try {
      return _normalizedText(first) == _normalizedText(second);
    } catch (_) {
      return false;
    }
  }

  static bool hintRevealsPassword(String hint, String password) {
    if (password.isEmpty) return false;
    return unicode
        .nfc(hint)
        .toLowerCase()
        .contains(_normalizedText(password).toLowerCase());
  }

  static Uint8List _profilePassword(
    Uint8List password, {
    required bool creating,
  }) {
    if (password.isEmpty || password.length > 4096)
      throw ArgumentError('Backup password input bounds');
    final String text;
    try {
      text = utf8.decode(password, allowMalformed: false);
    } catch (_) {
      throw ArgumentError('Invalid backup password encoding');
    }
    return _encodeText(text, creating: creating);
  }

  static Uint8List _hintBytes(String hint) {
    final bytes = Uint8List.fromList(utf8.encode(hint));
    if (utf8.decode(bytes) != hint ||
        bytes.length > maxHintBytes ||
        hint.runes.any(
          (r) =>
              r < 32 ||
              (r >= 0x7f && r <= 0x9f) ||
              (r >= 0x202a && r <= 0x202e) ||
              (r >= 0x2066 && r <= 0x2069),
        )) {
      throw ArgumentError('Invalid backup hint');
    }
    return bytes;
  }

  static void validateHint(String hint) {
    _hintBytes(hint);
  }

  static int encodedLengthFromPrefix(Uint8List prefix) {
    if (prefix.length != 10)
      throw const FormatException('Password backup prefix bounds');
    for (var i = 0; i < _magic.length; i++) {
      if (prefix[i] != _magic[i])
        throw const FormatException('Unsupported password backup profile');
    }
    final count = ByteData.sublistView(prefix, 8, 10).getUint16(0, Endian.big);
    if (count > maxHintBytes)
      throw const FormatException('Password backup hint bounds');
    return _fixed + count + _cipherBytes;
  }

  static ExperimentalPasswordBackupHint inspect(Uint8List encoded) {
    if (encoded.length < _fixed + _cipherBytes ||
        encoded.length > maxEncodedBytes) {
      throw const FormatException('Password backup header bounds');
    }
    for (var i = 0; i < _magic.length; i++) {
      if (encoded[i] != _magic[i])
        throw const FormatException('Unsupported password backup profile');
    }
    final count = ByteData.sublistView(encoded, 8, 10).getUint16(0, Endian.big);
    if (count > maxHintBytes ||
        encoded.length != _fixed + count + _cipherBytes) {
      throw const FormatException('Password backup hint bounds');
    }
    try {
      final hint = utf8.decode(
        Uint8List.sublistView(encoded, _fixed, _fixed + count),
      );
      _hintBytes(hint);
      return ExperimentalPasswordBackupHint(hint, encoded.length);
    } catch (_) {
      throw const FormatException('Invalid password backup hint');
    }
  }

  Future<Uint8List> seal({
    required Uint8List kit,
    required Uint8List password,
    String hint = '',
    required void Function() checkActive,
  }) async {
    checkActive();
    final publicHint = _hintBytes(hint);
    // Validate the secret before any expensive derivation. Never write it raw.
    final material = ExperimentalRecoveryKitCodec.decode(
      sodium: sodium,
      encoded: kit,
    );
    material.dispose();
    final normalized = _profilePassword(password, creating: true);
    SecureKey? key;
    Uint8List? copy;
    try {
      if (hintRevealsPassword(hint, utf8.decode(normalized)))
        throw ArgumentError('Backup password or hint policy');
      final aad = Uint8List(_fixed + publicHint.length)
        ..setRange(0, 8, _magic)
        ..setRange(10, 26, sodium.randombytes.buf(16))
        ..setRange(26, _fixed, sodium.randombytes.buf(24))
        ..setRange(_fixed, _fixed + publicHint.length, publicHint);
      ByteData.sublistView(
        aad,
        8,
        10,
      ).setUint16(0, publicHint.length, Endian.big);
      copy = Uint8List.fromList(kit);
      key = await _worker.derive(
        password: normalized,
        salt: Uint8List.sublistView(aad, 10, 26),
        checkActive: checkActive,
      );
      checkActive();
      final cipher = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: copy,
        nonce: Uint8List.sublistView(aad, 26, _fixed),
        key: key,
        additionalData: aad,
      );
      checkActive();
      return Uint8List.fromList([...aad, ...cipher]);
    } finally {
      try {
        key?.dispose();
      } finally {
        copy?.fillRange(0, copy.length, 0);
        normalized.fillRange(0, normalized.length, 0);
      }
    }
  }

  Future<Uint8List> open({
    required Uint8List encoded,
    required Uint8List password,
    required void Function() checkActive,
  }) async {
    if (encoded.length > maxEncodedBytes)
      throw const FormatException('Password backup header bounds');
    final copy = Uint8List.fromList(encoded);
    inspect(copy); // Refuse unknown KDF/memory profiles before scheduling.
    checkActive();
    SecureKey? key;
    Uint8List? plaintext, normalized;
    try {
      normalized = _profilePassword(password, creating: false);
      final count = ByteData.sublistView(copy, 8, 10).getUint16(0, Endian.big);
      key = await _worker.derive(
        password: normalized,
        salt: Uint8List.sublistView(copy, 10, 26),
        checkActive: checkActive,
      );
      checkActive();
      try {
        plaintext = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
          cipherText: Uint8List.sublistView(copy, _fixed + count),
          nonce: Uint8List.sublistView(copy, 26, _fixed),
          key: key,
          additionalData: Uint8List.sublistView(copy, 0, _fixed + count),
        );
      } on SodiumException {
        throw ExperimentalBackupPasswordRejected();
      }
      checkActive();
      final material = ExperimentalRecoveryKitCodec.decode(
        sodium: sodium,
        encoded: plaintext,
      );
      material.dispose();
      final result = plaintext;
      plaintext = null;
      return result; // Owned mutable secret; caller MUST clear after use.
    } finally {
      try {
        key?.dispose();
      } finally {
        plaintext?.fillRange(0, plaintext.length, 0);
        normalized?.fillRange(0, normalized.length, 0);
      }
    }
  }
}
