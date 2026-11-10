/// Synthetic-only operation envelope. Not a durable journal or approved format.
/// Authentication does not establish freshness, writer ownership or safe cleanup.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_operation_record.dart';

/// Created only after envelope authentication and current-digest comparison.
/// The supplied session callback and expected digest must themselves be trusted.
final class ExperimentalCurrentOperationProof {
  ExperimentalCurrentOperationProof._(
    this._record,
    Uint8List vaultId,
    this._checkActive,
  ) : _vaultId = Uint8List.fromList(vaultId);
  final ExperimentalOperationRecord _record;
  final Uint8List _vaultId;
  final void Function() _checkActive;

  void checkActive() => _checkActive();
  ExperimentalOperationRecord readRecord() {
    checkActive();
    return _record;
  }

  Uint8List get vaultId {
    checkActive();
    return Uint8List.fromList(_vaultId);
  }
}

final class ExperimentalOperationEnvelope {
  ExperimentalOperationEnvelope._();
  static const _headerBytes = 5 + 16 + 16 + 24;
  static const encodedBytes =
      _headerBytes + ExperimentalOperationRecord.encodedBytes + 16;
  static const _domain = [0x44, 0x53, 0x4f, 0x45, 1]; // DSOE v1

  /// Unkeyed digest for comparison with independently trusted current state.
  /// A digest stored alongside a replayable envelope does not prevent rollback.
  static Uint8List digest(SodiumSumo sodium, Uint8List encoded) {
    if (encoded.length != encodedBytes) {
      throw const FormatException('Invalid synthetic envelope length');
    }
    return sodium.crypto.genericHash.call(message: encoded, outLen: 32);
  }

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

  /// Requires an independently trusted current digest. This cannot detect a
  /// rollback of both the envelope and its supposedly trusted digest.
  static ExperimentalOperationRecord openIfDigestMatches({
    required SodiumSumo sodium,
    required SecureKey journalKey,
    required Uint8List expectedVaultId,
    required Uint8List expectedOperationId,
    required Uint8List expectedPayloadId,
    required Uint8List expectedCurrentDigest,
    required Uint8List encoded,
    required void Function() checkActive,
  }) {
    if (encoded.length != encodedBytes ||
        expectedCurrentDigest.length != 32 ||
        expectedVaultId.length != 16 ||
        expectedOperationId.length != 16 ||
        expectedPayloadId.length != 16) {
      throw const FormatException('Invalid synthetic current-record input');
    }
    final snapshot = Uint8List.fromList(encoded);
    final digestSnapshot = Uint8List.fromList(expectedCurrentDigest);
    final vaultSnapshot = Uint8List.fromList(expectedVaultId);
    final operationSnapshot = Uint8List.fromList(expectedOperationId);
    final payloadSnapshot = Uint8List.fromList(expectedPayloadId);
    checkActive();
    if (!sodium.memcmp(digest(sodium, snapshot), digestSnapshot)) {
      throw const FormatException('Synthetic operation record is not current');
    }
    return open(
      sodium: sodium,
      journalKey: journalKey,
      expectedVaultId: vaultSnapshot,
      expectedOperationId: operationSnapshot,
      expectedPayloadId: payloadSnapshot,
      encoded: snapshot,
      checkActive: checkActive,
    );
  }

  /// This proof cannot protect against rollback of the trusted digest itself.
  static ExperimentalCurrentOperationProof openCurrent({
    required SodiumSumo sodium,
    required SecureKey journalKey,
    required Uint8List expectedVaultId,
    required Uint8List expectedOperationId,
    required Uint8List expectedPayloadId,
    required Uint8List expectedCurrentDigest,
    required Uint8List encoded,
    required void Function() checkActive,
  }) {
    final vault = Uint8List.fromList(expectedVaultId);
    final record = openIfDigestMatches(
      sodium: sodium,
      journalKey: journalKey,
      expectedVaultId: vault,
      expectedOperationId: expectedOperationId,
      expectedPayloadId: expectedPayloadId,
      expectedCurrentDigest: expectedCurrentDigest,
      encoded: encoded,
      checkActive: checkActive,
    );
    checkActive();
    return ExperimentalCurrentOperationProof._(record, vault, checkActive);
  }
}
