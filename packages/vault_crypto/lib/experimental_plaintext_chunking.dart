/// Bounded synthetic intake normalization; not a production source adapter.
library;

import 'dart:typed_data';

import 'experimental_stream_encryption.dart';

final class ExperimentalPlaintextChunking {
  ExperimentalPlaintextChunking._();

  /// Coalesces provider fragments to full 64 KiB blocks plus one final tail.
  /// Rejects empty/oversized source events; preserves byte and cancellation
  /// bounds independent of fragment count. Does not interrupt a stalled source.
  /// Yielded blocks are borrowed and cleared after the consumer advances;
  /// consumers retaining plaintext must copy it within that event.
  static Stream<Uint8List> normalize(
    Stream<Uint8List> source,
    void Function() checkActive,
  ) async* {
    const size = ExperimentalStreamEncryption.maxChunkBytes;
    var pending = Uint8List(size), filled = 0, total = 0;
    try {
      await for (final sourceChunk in source) {
        checkActive();
        if (sourceChunk.isEmpty || sourceChunk.length > size)
          throw ArgumentError('Source chunk bounds');
        total += sourceChunk.length;
        if (total > ExperimentalStreamEncryption.maxFileBytes)
          throw ArgumentError('File exceeds configured size limit');
        // Snapshot source bytes across downstream async yields.
        final chunk = Uint8List.fromList(sourceChunk);
        try {
          var offset = 0;
          while (offset < chunk.length) {
            final count = (chunk.length - offset < size - filled)
                ? chunk.length - offset
                : size - filled;
            pending.setRange(filled, filled + count, chunk, offset);
            filled += count;
            offset += count;
            if (filled == size) {
              final block = pending;
              pending = Uint8List(size);
              filled = 0;
              try {
                yield block;
                checkActive();
              } finally {
                block.fillRange(0, block.length, 0);
              }
            }
          }
        } finally {
          chunk.fillRange(0, chunk.length, 0);
        }
      }
      checkActive();
      if (filled > 0) {
        final tail = Uint8List.fromList(pending.sublist(0, filled));
        try {
          yield tail;
          checkActive();
        } finally {
          tail.fillRange(0, tail.length, 0);
        }
      }
    } finally {
      pending.fillRange(0, pending.length, 0);
    }
  }
}
