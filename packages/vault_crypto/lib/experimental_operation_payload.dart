/// Synthetic authenticated-record payload verification; not a storage adapter.
/// The caller must first authenticate the record and establish trusted IDs.
/// Quarantine privacy, lifecycle coordination and publication are not provided.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_import_operation.dart';

import 'experimental_context.dart';
import 'experimental_operation_envelope.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_stream_framing.dart';
import 'experimental_stream_pipeline.dart';

final class _TrackedQuarantine implements ExperimentalPlaintextQuarantine {
  _TrackedQuarantine(this.inner);
  final ExperimentalPlaintextQuarantine inner;
  Future<void>? _discard;
  @override
  Future<void> append(Uint8List chunk) => inner.append(chunk);
  @override
  Future<void> discard() => _discard ??= inner.discard();
}

final class ExperimentalOperationPayload {
  ExperimentalOperationPayload._();

  /// Hash and decrypt the same bounded ciphertext stream. On any failure,
  /// attempts to discard staged plaintext; successful data stays unpublished.
  static Future<void> verifyToQuarantine({
    required SodiumSumo sodium,
    required SecureKey contentKey,
    required ExperimentalCurrentOperationProof operation,
    required ExperimentalPayloadContext context,
    required Stream<Uint8List> ciphertext,
    required ExperimentalPlaintextQuarantine quarantine,
    required void Function() checkActive,
  }) async {
    final staged = _TrackedQuarantine(quarantine);
    void check() {
      operation.checkActive();
      checkActive();
    }

    var accepted = false;
    final hasher = sodium.crypto.genericHash.createConsumer(outLen: 32);
    var hashClosed = false;
    var size = 0;
    Stream<Uint8List> checked() async* {
      await for (final chunk in ciphertext) {
        check();
        if (chunk.isEmpty ||
            chunk.length > ExperimentalStreamFraming.maxInputChunkBytes) {
          throw const FormatException('Invalid ciphertext chunk');
        }
        size += chunk.length;
        if (size > operation.readRecord().ciphertextBytes)
          throw const FormatException('Ciphertext too large');
        final snapshot = Uint8List.fromList(chunk);
        hasher.add(snapshot);
        yield snapshot;
      }
      check();
    }

    try {
      check();
      final authenticatedRecord = operation.readRecord();
      if (!sodium.memcmp(operation.vaultId, context.vaultId)) {
        throw const FormatException('Vault identity mismatch');
      }
      if (authenticatedRecord.state != ExperimentalImportState.verified &&
          authenticatedRecord.state != ExperimentalImportState.published &&
          authenticatedRecord.state != ExperimentalImportState.committed) {
        throw const FormatException('Operation is not verified');
      }
      if (!sodium.memcmp(authenticatedRecord.payloadId, context.payloadId)) {
        throw const FormatException('Payload identity mismatch');
      }
      await ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: sodium,
        key: contentKey,
        context: context,
        ciphertext: checked(),
        quarantine: staged,
        checkActive: check,
      );
      final digest = await hasher.close();
      hashClosed = true;
      check();
      if (size != authenticatedRecord.ciphertextBytes ||
          !sodium.memcmp(digest, authenticatedRecord.ciphertextDigest)) {
        throw const FormatException('Ciphertext does not match operation');
      }
      accepted = true;
    } finally {
      try {
        if (!hashClosed) await hasher.close();
      } finally {
        if (!accepted) await staged.discard();
      }
    }
  }
}
