/// Synthetic recovery-kit candidate, not an admitted or saved recovery setup.
/// Encoding is plaintext secret material; never log, cache or bundle in backup.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

/// Owns one parsed recovery secret. Transfer it exactly once to trusted core
/// code, which must dispose it; disposal otherwise clears this owner's key.
/// This is a kit parser, never a getter for an enrolled wallet's root key.
final class ExperimentalRecoveryKitMaterial {
  ExperimentalRecoveryKitMaterial._(this._vault, this._envelope, this._secret);
  final Uint8List _vault, _envelope;
  SecureKey? _secret;
  Uint8List get vaultId => Uint8List.fromList(_vault);
  Uint8List get envelopeId => Uint8List.fromList(_envelope);

  SecureKey takeSecret() {
    final secret = _secret;
    if (secret == null)
      throw StateError('Recovery kit secret already released');
    _secret = null;
    return secret;
  }

  void dispose() {
    _secret?.dispose();
    _secret = null;
  }

  @override
  String toString() => 'Recovery kit (secret concealed)';
}

/// Fixed candidate bytes: DSRK/version1/suite1/purpose1 + vault16 + envelope16
/// + independent secret32 + unkeyed BLAKE2b-256 checksum32. Canonical padded
/// RFC4648 base64url uses Dart's SDK codec. Checksum is error detection ONLY;
/// exact envelope AEAD and inventory/catalog verification establish recovery.
/// This format intentionally contains neither a root key nor an envelope.
final class ExperimentalRecoveryKitCodec {
  ExperimentalRecoveryKitCodec._();
  static const _prefix = 'DOCSAFE-RECOVERY-1:';
  static const _header = [0x44, 0x53, 0x52, 0x4b, 1, 1, 1];
  static const _bodyBytes = 71;
  static const _wireBytes = _bodyBytes + 32;
  static const encodedBytes = 159; // 19-byte prefix +140 padded ASCII bytes.
  static final _alphabet = RegExp(r'^[A-Za-z0-9_-]{138}==$');

  static bool _id(Uint8List id) =>
      id.length == 16 && id.any((byte) => byte != 0);

  /// Explicit plaintext export. Caller owns/wipes the result and must arrange a
  /// protected user-selected saved copy. Managed codec strings/intermediates
  /// cannot be guaranteed erased; this API promises no OS/UI secret handling.
  static Uint8List encode({
    required SodiumSumo sodium,
    required Uint8List vaultId,
    required Uint8List envelopeId,
    required SecureKey recoveryKey,
  }) {
    if (!_id(vaultId) || !_id(envelopeId) || recoveryKey.length != 32) {
      throw ArgumentError('Recovery kit context bounds');
    }
    final body = Uint8List(_bodyBytes)
      ..setRange(0, 7, _header)
      ..setRange(7, 23, vaultId)
      ..setRange(23, 39, envelopeId);
    Uint8List? wire, checksum;
    try {
      recoveryKey.runUnlockedSync((secret) => body.setRange(39, 71, secret));
      checksum = sodium.crypto.genericHash.call(message: body, outLen: 32);
      wire = Uint8List(_wireBytes)
        ..setRange(0, _bodyBytes, body)
        ..setRange(_bodyBytes, _wireBytes, checksum);
      return ascii.encode('$_prefix${base64Url.encode(wire)}');
    } finally {
      body.fillRange(0, body.length, 0);
      wire?.fillRange(0, wire.length, 0);
      checksum?.fillRange(0, checksum.length, 0);
    }
  }

  /// Bounds before copying/decoding. All malformed-input errors omit input and
  /// nested codec exceptions, which can otherwise include the plaintext secret.
  static ExperimentalRecoveryKitMaterial decode({
    required SodiumSumo sodium,
    required Uint8List encoded,
  }) {
    if (encoded.length != encodedBytes) {
      throw const FormatException('Invalid recovery kit');
    }
    Uint8List? wire, checksum;
    try {
      final text = ascii.decode(encoded, allowInvalid: false);
      if (!text.startsWith(_prefix)) {
        throw const FormatException('Invalid recovery kit');
      }
      final value = text.substring(_prefix.length);
      if (!_alphabet.hasMatch(value)) {
        throw const FormatException('Invalid recovery kit');
      }
      wire = base64Url.decode(value);
      if (wire.length != _wireBytes || base64Url.encode(wire) != value) {
        throw const FormatException('Invalid recovery kit');
      }
      for (var i = 0; i < _header.length; i++) {
        if (wire[i] != _header[i]) {
          throw const FormatException('Invalid recovery kit');
        }
      }
      final vault = Uint8List.fromList(wire.sublist(7, 23)),
          envelope = Uint8List.fromList(wire.sublist(23, 39));
      if (!_id(vault) || !_id(envelope)) {
        throw const FormatException('Invalid recovery kit');
      }
      checksum = sodium.crypto.genericHash.call(
        message: Uint8List.sublistView(wire, 0, _bodyBytes),
        outLen: 32,
      );
      if (!sodium.memcmp(checksum, Uint8List.sublistView(wire, _bodyBytes))) {
        throw const FormatException('Invalid recovery kit');
      }
      return ExperimentalRecoveryKitMaterial._(
        vault,
        envelope,
        sodium.secureCopy(Uint8List.sublistView(wire, 39, 71)),
      );
    } on FormatException {
      throw const FormatException('Invalid recovery kit');
    } finally {
      wire?.fillRange(0, wire.length, 0);
      checksum?.fillRange(0, checksum.length, 0);
    }
  }
}
