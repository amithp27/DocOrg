/// Synthetic-only streaming decryption experiment; not for real vault data.
///
/// Quarantine implementations must not expose staged plaintext before this
/// method succeeds. This API cannot itself guarantee filesystem privacy,
/// crash cleanup, secure erasure, lifecycle locking, or atomic publication.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_stream_encryption.dart';

/// A private, unpublished destination. [discard] must remove staged output.
abstract interface class ExperimentalPlaintextQuarantine {
  /// Receives a borrowed chunk; copy it before returning if retaining it.
  Future<void> append(Uint8List chunk);
  Future<void> discard();
}

final class ExperimentalStreamDecryption {
  ExperimentalStreamDecryption._();

  /// On success, the caller may arrange publication only after its own current
  /// unlock/session checks. Failure attempts to discard all staged plaintext.
  /// The stream must be a stable snapshot: external storage and lifecycle
  /// policies are not implemented here. No support for production files.
  static Future<void> decryptToQuarantine({
    required SodiumSumo sodium,
    required SecureKey key,
    required Uint8List context,
    required Stream<Uint8List> frames,
    required ExperimentalPlaintextQuarantine quarantine,
    required void Function() checkActive,
  }) async {
    var complete = false;
    try {
      if (context.isEmpty ||
          context.length > ExperimentalStreamEncryption.maxContextBytes) {
        throw ArgumentError('Authentication context length is out of bounds');
      }
      final aad = Uint8List.fromList(context);
      var count = 0;
      var declaredPlaintext = 0;
      var sourceFinished = false;
      var finalSeen = false;
      var outputBytes = 0;
      Stream<SecretStreamCipherMessage> checkedFrames() async* {
        await for (final frame in frames) {
          checkActive();
          count++;
          if (count > ExperimentalStreamEncryption.maxDataFrames + 1) {
            throw const FormatException('Too many encrypted frames');
          }
          if (count == 1) {
            if (frame.length != sodium.crypto.secretStream.headerBytes) {
              throw const FormatException('Invalid stream header');
            }
          } else {
            final size = frame.length - sodium.crypto.secretStream.aBytes;
            if (size < 0 || size > ExperimentalStreamEncryption.maxChunkBytes) {
              throw const FormatException(
                'Encrypted frame length out of bounds',
              );
            }
            declaredPlaintext += size;
            if (declaredPlaintext > ExperimentalStreamEncryption.maxFileBytes) {
              throw const FormatException('Encrypted document exceeds limit');
            }
          }
          yield SecretStreamCipherMessage(
            Uint8List.fromList(frame),
            additionalData: aad,
          );
        }
        sourceFinished = true;
      }

      checkActive();
      await for (final part in sodium.crypto.secretStream.pullEx(
        cipherStream: checkedFrames(),
        key: key,
      )) {
        try {
          checkActive();
          if (finalSeen ||
              (part.tag != SecretStreamMessageTag.message &&
                  part.tag != SecretStreamMessageTag.finalPush)) {
            throw const FormatException('Unexpected authenticated frame tag');
          }
          outputBytes += part.message.length;
          if (outputBytes > ExperimentalStreamEncryption.maxFileBytes) {
            throw const FormatException('Plaintext exceeds limit');
          }
          await quarantine.append(part.message);
          checkActive();
          finalSeen = part.tag == SecretStreamMessageTag.finalPush;
        } finally {
          part.message.fillRange(0, part.message.length, 0);
        }
      }
      checkActive();
      if (!sourceFinished ||
          count < 2 ||
          !finalSeen ||
          outputBytes != declaredPlaintext) {
        throw const FormatException(
          'Complete authenticated document is missing',
        );
      }
      complete = true;
    } finally {
      if (!complete) await quarantine.discard();
    }
  }
}
