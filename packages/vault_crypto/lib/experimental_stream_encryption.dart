/// Synthetic-only streaming encryption experiment. Not a persistent format.
///
/// The consumer MUST discard every emitted frame if this stream fails or is
/// cancelled. Production code needs transactional ciphertext staging, lifecycle
/// revocation, a reviewed format, and independent security/device review.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

final class ExperimentalStreamEncryption {
  ExperimentalStreamEncryption._();

  static const int maxFileBytes = 250 * 1024 * 1024;
  static const int maxChunkBytes = 64 * 1024;
  static const int maxContextBytes = 4096;
  static const int maxDataFrames = maxFileBytes ~/ maxChunkBytes + 1;

  /// Input must be nonempty chunks of at most 64 KiB, up to 250 MiB total.
  /// Empty files are represented by an empty input stream. The producer must not
  /// mutate a chunk until the consumer has advanced to its next event.
  /// The caller owns and must keep [key] valid until the stream finishes.
  static Stream<Uint8List> encrypt({
    required SodiumSumo sodium,
    required SecureKey key,
    required Uint8List context,
    required Stream<Uint8List> plaintext,
  }) async* {
    if (context.isEmpty || context.length > maxContextBytes) {
      throw ArgumentError('Authentication context length is out of bounds');
    }
    final aad = Uint8List.fromList(context);

    // One-chunk lookahead allows the final message to carry the final tag,
    // including when the last chunk is exactly the chunk-size boundary.
    Stream<SecretStreamPlainMessage> messages() async* {
      Uint8List? pending;
      var total = 0;
      var chunkCount = 0;
      try {
        await for (final chunk in plaintext) {
          if (chunk.isEmpty || chunk.length > maxChunkBytes) {
            throw ArgumentError('Input chunk length is out of bounds');
          }
          chunkCount++;
          if (chunkCount > maxDataFrames) {
            throw ArgumentError('Too many input chunks');
          }
          total += chunk.length;
          if (total > maxFileBytes) throw ArgumentError('File exceeds 250 MiB');
          final previous = pending;
          pending = Uint8List.fromList(chunk);
          if (previous != null) {
            try {
              yield SecretStreamPlainMessage(previous, additionalData: aad);
            } finally {
              previous.fillRange(0, previous.length, 0);
            }
          }
        }
        final last = pending ?? Uint8List(0);
        try {
          yield SecretStreamPlainMessage(
            last,
            additionalData: aad,
            tag: SecretStreamMessageTag.finalPush,
          );
        } finally {
          last.fillRange(0, last.length, 0);
          pending = null;
        }
      } finally {
        pending?.fillRange(0, pending.length, 0);
      }
    }

    await for (final frame in sodium.crypto.secretStream.pushEx(
      messageStream: messages(),
      key: key,
    )) {
      yield Uint8List.fromList(frame.message);
    }
  }
}
