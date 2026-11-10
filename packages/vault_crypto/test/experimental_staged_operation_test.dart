@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_import_operation.dart';
import 'package:vault_core/experimental_operation_record.dart';
import 'package:vault_core/vault_core.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_operation_envelope.dart';
import 'package:vault_crypto/experimental_operation_payload.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/src/native/experimental_ciphertext_spool.dart';

final class _SyntheticSink implements ExperimentalPlaintextQuarantine {
  int bytes = 0;
  bool discarded = false;
  @override
  Future<void> append(Uint8List chunk) async {
    if (chunk.any((value) => value != 0)) throw StateError('Unexpected data');
    bytes += chunk.length;
  }

  @override
  Future<void> discard() async {
    discarded = true;
    bytes = 0;
  }
}

Uint8List _id(int value) => Uint8List(16)..[15] = value;

void main() {
  test('synthetic staged payload requires current authenticated operation and session', () async {
    final sodium = await SodiumSumoInit.init();
    final directory = await Directory.systemTemp.createTemp(
      'docsafe-op-proof-',
    );
    final rootKey = sodium.secureRandom(32),
        contentKey = sodium.secureRandom(32);
    final epoch = OperationEpoch(), ticket = epoch.capture();
    void check() {
      if (!epoch.accepts(ticket)) throw StateError('Locked');
    }

    final operation = ExperimentalImportOperation(epoch);
    final journalKey = ExperimentalOperationEnvelope.deriveSyntheticJournalKey(
      sodium: sodium,
      rootKey: rootKey,
      checkActive: check,
    );
    ExperimentalCiphertextSpool? spool;
    try {
      final context = ExperimentalPayloadContext(
        vaultId: _id(1),
        documentId: _id(2),
        payloadId: _id(3),
      );
      spool = await ExperimentalCiphertextSpool.write(
        parent: directory,
        ciphertext: ExperimentalStreamPipeline.encrypt(
          sodium: sodium,
          key: contentKey,
          context: context,
          plaintext: Stream.value(Uint8List(65536)),
          checkActive: check,
        ),
        checkActive: check,
      );
      final sink = _SyntheticSink();
      await ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: sodium,
        key: contentKey,
        context: context,
        ciphertext: spool.read(),
        quarantine: sink,
        checkActive: check,
      );
      expect(sink.bytes, 65536);
      expect(sink.discarded, isFalse);
      operation.markVerified();
      final record = ExperimentalOperationRecord(
        operationId: _id(4),
        payloadId: _id(3),
        state: ExperimentalImportState.verified,
        ciphertextBytes: await spool.length(),
        ciphertextDigest: await sodium.crypto.genericHash.stream(
          messages: spool.read(),
          outLen: 32,
        ),
      );
      final sealed = ExperimentalOperationEnvelope.seal(
        sodium: sodium,
        journalKey: journalKey,
        vaultId: _id(1),
        record: record,
        checkActive: check,
      );
      final trustedDigest = ExperimentalOperationEnvelope.digest(
        sodium,
        sealed,
      );
      final journal = File('${directory.path}/synthetic-operation.bin');
      await journal.writeAsBytes(sealed, flush: true);
      final reread = await journal.readAsBytes();
      epoch.invalidate();
      expect(operation.markPublished, throwsStateError);
      expect(
        () => ExperimentalOperationEnvelope.openIfDigestMatches(
          sodium: sodium,
          journalKey: journalKey,
          expectedVaultId: _id(1),
          expectedOperationId: _id(4),
          expectedPayloadId: _id(3),
          expectedCurrentDigest: trustedDigest,
          encoded: reread,
          checkActive: check,
        ),
        throwsStateError,
      );
      final freshEpoch = OperationEpoch(), freshTicket = freshEpoch.capture();
      void freshCheck() {
        if (!freshEpoch.accepts(freshTicket)) throw StateError('Locked');
      }

      ExperimentalOperationRecord open(Uint8List data) =>
          ExperimentalOperationEnvelope.openIfDigestMatches(
            sodium: sodium,
            journalKey: journalKey,
            expectedVaultId: _id(1),
            expectedOperationId: _id(4),
            expectedPayloadId: _id(3),
            expectedCurrentDigest: trustedDigest,
            encoded: data,
            checkActive: freshCheck,
          );
      expect(open(reread).ciphertextBytes, await spool.length());
      final restored = _SyntheticSink();
      await ExperimentalOperationPayload.verifyToQuarantine(
        sodium: sodium,
        contentKey: contentKey,
        operation: ExperimentalOperationEnvelope.openCurrent(
          sodium: sodium,
          journalKey: journalKey,
          expectedVaultId: _id(1),
          expectedOperationId: _id(4),
          expectedPayloadId: _id(3),
          expectedCurrentDigest: trustedDigest,
          encoded: reread,
          checkActive: freshCheck,
        ),
        context: context,
        ciphertext: spool.read(),
        quarantine: restored,
        checkActive: freshCheck,
      );
      expect(restored.bytes, 65536);
      final changed = Uint8List.fromList(reread)..[reread.length - 1] ^= 1;
      expect(() => open(changed), throwsFormatException);
    } finally {
      try {
        await spool?.dispose();
      } finally {
        journalKey.dispose();
        contentKey.dispose();
        rootKey.dispose();
        if (await directory.exists()) await directory.delete(recursive: true);
      }
    }
  });
}
