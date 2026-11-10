/// Synthetic-only operation envelope. Not a durable journal or approved format.
/// Authentication does not establish freshness, writer ownership or safe cleanup.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_operation_record.dart';

final class ExperimentalOperationEnvelope {
  ExperimentalOperationEnvelope._();
  static const _headerBytes = 5 + 16 + 16 + 24;
  static const encodedBytes =
      _headerBytes + ExperimentalOperationRecord.encodedBytes + 16;
  static const _domain = [0x44, 0x53, 0x4f, 0x45, 1]; // DSOE v1

  /// Candidate purpose separation only. Context and ID are not a frozen
  /// registry; the caller owns and must dispose the returned synthetic key.
  static SecureKey deriveSyntheticJournalKey({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required void Function() checkActive,
  }) {
    checkActive();
    if (rootKey.length != 32) throw ArgumentError('Invalid synthetic root key');
    final derived = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: 'DSJRNL01',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    try {
      checkActive();
      return derived;
    } catch (_) {
      derived.dispose();
      rethrow;
    }
  }

  static void _validate(
    SecureKey key,
    Uint8List vaultId,
    Uint8List operationId,
  ) {
    if (key.length != 32 ||
        vaultId.length != 16 ||
        operationId.length != 16 ||
        vaultId.every((v) => v == 0) ||
        operationId.every((v) => v == 0)) {
      throw ArgumentError('Invalid synthetic envelope inputs');
    }
  }

  /// The caller must derive a separate journal key and keep it private.
  static Uint8List seal({
    required SodiumSumo sodium,
    required SecureKey journalKey,
    required Uint8List vaultId,
    required ExperimentalOperationRecord record,
    required void Function() checkActive,
  }) {
    checkActive();
    final operationId = record.operationId;
    _validate(journalKey, vaultId, operationId);
    final header = Uint8List(_headerBytes);
    header.setRange(0, 5, _domain);
    header.setRange(5, 21, vaultId);
    header.setRange(21, 37, operationId);
    final nonce = sodium.randombytes.buf(24);
    header.setRange(37, _headerBytes, nonce);
    final plain = record.encode();
    try {
      final cipher = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plain,
        nonce: nonce,
        key: journalKey,
        additionalData: header,
      );
      checkActive();
      return Uint8List.fromList([...header, ...cipher]);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Expected IDs must come from trusted state, not from the envelope itself.
  static ExperimentalOperationRecord open({
    required SodiumSumo sodium,
    required SecureKey journalKey,
    required Uint8List expectedVaultId,
    required Uint8List expectedOperationId,
    required Uint8List expectedPayloadId,
    required Uint8List encoded,
    required void Function() checkActive,
  }) {
    checkActive();
    _validate(journalKey, expectedVaultId, expectedOperationId);
    if (expectedPayloadId.length != 16 || encoded.length != encodedBytes) {
      throw const FormatException('Invalid synthetic envelope length');
    }
    for (var i = 0; i < _domain.length; i++) {
      if (encoded[i] != _domain[i])
        throw const FormatException('Invalid envelope domain');
    }
    if (!sodium.memcmp(
          Uint8List.sublistView(encoded, 5, 21),
          expectedVaultId,
        ) ||
        !sodium.memcmp(
          Uint8List.sublistView(encoded, 21, 37),
          expectedOperationId,
        )) {
      throw const FormatException('Envelope identity mismatch');
    }
    final header = Uint8List.sublistView(encoded, 0, _headerBytes);
    final plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(encoded, _headerBytes),
      nonce: Uint8List.sublistView(encoded, 37, _headerBytes),
      key: journalKey,
      additionalData: header,
    );
    try {
      final record = ExperimentalOperationRecord.decode(plain);
      if (!sodium.memcmp(record.operationId, expectedOperationId) ||
          !sodium.memcmp(record.payloadId, expectedPayloadId)) {
        throw const FormatException('Record identity mismatch');
      }
      checkActive();
      return record;
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }
}
