@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_import_operation.dart';
import 'package:vault_core/experimental_operation_record.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_operation_envelope.dart';
import 'package:vault_crypto/experimental_operation_payload.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';

final class _Sink implements ExperimentalPlaintextQuarantine {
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
  test('authenticated synthetic staged payload fails safely after partial process exit', () async {
    final sodium = await SodiumSumoInit.init();
    final root = await Directory.systemTemp.createTemp('docsafe-auth-crash-');
    final contentKey = sodium.secureRandom(32),
        journalKey = sodium.secureRandom(32);
    try {
      final context = ExperimentalPayloadContext(
        vaultId: _id(1),
        documentId: _id(2),
        payloadId: _id(3),
      );
      final chunks = await ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: contentKey,
        context: context,
        plaintext: Stream.fromIterable([Uint8List(65536), Uint8List(65536)]),
        checkActive: () {},
      ).toList();
      final builder = BytesBuilder(copy: false);
      for (final chunk in chunks) {
        builder.add(chunk);
      }
      final payload = builder.takeBytes();
      final record = ExperimentalOperationRecord(
        operationId: _id(4),
        payloadId: _id(3),
        state: ExperimentalImportState.verified,
        ciphertextBytes: payload.length,
        ciphertextDigest: sodium.crypto.genericHash.call(
          message: payload,
          outLen: 32,
        ),
      );
      final envelope = ExperimentalOperationEnvelope.seal(
        sodium: sodium,
        journalKey: journalKey,
        vaultId: _id(1),
        record: record,
        checkActive: () {},
      );
      // Trusted digest and keys stay with the test parent, never loaded from the fixture.
      final trustedDigest = ExperimentalOperationEnvelope.digest(
        sodium,
        envelope,
      );
      await File('${root.path}/fixture-envelope').writeAsBytes(envelope);
      await File('${root.path}/fixture-payload').writeAsBytes(payload);
      final worker = File(
        'test/support/synthetic_authenticated_crash_worker.dart',
      ).absolute;
      for (final stage in ['partial', 'complete']) {
        final result = await Process.run(Platform.resolvedExecutable, [
          worker.path,
          root.path,
          stage,
        ]);
        expect(result.exitCode, 73);
        final stagedEnvelope = await File('${root.path}/staged-envelope')
            .readAsBytes();
        final authenticated = ExperimentalOperationEnvelope.openIfDigestMatches(
          sodium: sodium,
          journalKey: journalKey,
          expectedVaultId: _id(1),
          expectedOperationId: _id(4),
          expectedPayloadId: _id(3),
          expectedCurrentDigest: trustedDigest,
          encoded: stagedEnvelope,
          checkActive: () {},
        );
        final sink = _Sink();
        final verification = ExperimentalOperationPayload.verifyToQuarantine(
          sodium: sodium,
          contentKey: contentKey,
          authenticatedRecord: authenticated,
          context: context,
          ciphertext: File('${root.path}/staged-payload')
              .openRead()
              .map(Uint8List.fromList),
          quarantine: sink,
          checkActive: () {},
        );
        if (stage == 'partial') {
          await expectLater(verification, throwsA(anything));
          expect(sink.discarded, isTrue);
          expect(sink.bytes, 0);
        } else {
          await verification;
          expect(sink.bytes, 131072);
          expect(sink.discarded, isFalse);
        }
        await File('${root.path}/staged-envelope').delete();
        await File('${root.path}/staged-payload').delete();
      }
    } finally {
      contentKey.dispose();
      journalKey.dispose();
      if (await root.exists()) await root.delete(recursive: true);
    }
  });
}
