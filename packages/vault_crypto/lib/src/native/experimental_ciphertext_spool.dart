/// Native-only synthetic ciphertext spool. Not an app storage implementation.
///
/// This temporary-file experiment does not establish app-private directory
/// permissions, directory fsync, atomic publication, journaling, crash cleanup
/// or protection against malicious paths/concurrent processes. Never use real
/// document or plaintext bytes with it.
library;

import 'dart:io';
import 'dart:typed_data';

import '../../experimental_stream_encryption.dart';
import '../../experimental_stream_framing.dart';

final class ExperimentalCiphertextSpool {
  ExperimentalCiphertextSpool._(this._directory, this._file);
  final Directory _directory;
  final File _file;
  bool _disposed = false;
  Future<void>? _disposal;

  // Conservative candidate max for configured plaintext limit plus all allowed frame overhead.
  static const int maxBytes =
      ExperimentalStreamEncryption.maxFileBytes +
      (ExperimentalStreamEncryption.maxDataFrames + 1) * (17 + 4) +
      64;

  /// Writes only synthetic ciphertext from a complete streaming operation.
  /// On source/write/session errors it closes and removes its temporary dir.
  static Future<ExperimentalCiphertextSpool> write({
    required Directory parent,
    required Stream<Uint8List> ciphertext,
    required void Function() checkActive,
  }) async {
    checkActive();
    final dir = await parent.createTemp('docsafe-cipher-proof-');
    final file = File('${dir.path}/ciphertext.bin');
    RandomAccessFile? sink;
    var complete = false;
    try {
      checkActive();
      sink = await file.open(mode: FileMode.writeOnly);
      var total = 0;
      await for (final chunk in ciphertext) {
        checkActive();
        if (chunk.isEmpty ||
            chunk.length > ExperimentalStreamFraming.maxInputChunkBytes) {
          throw const FormatException('Spool chunk size out of bounds');
        }
        total += chunk.length;
        if (total > maxBytes)
          throw const FormatException('Spool exceeds bounds');
        // The source can reuse/mutate its chunk after yielding.
        await sink.writeFrom(Uint8List.fromList(chunk));
        checkActive();
      }
      checkActive();
      await sink.flush();
      checkActive();
      await sink.close();
      sink = null;
      checkActive();
      complete = true;
      return ExperimentalCiphertextSpool._(dir, file);
    } finally {
      if (!complete) {
        try {
          await sink?.close();
        } finally {
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      }
    }
  }

  /// Bounded read chunks; still untrusted until the complete stream verifies.
  Stream<Uint8List> read() async* {
    if (_disposed) throw StateError('Spool disposed');
    await for (final bytes in _file.openRead()) {
      if (_disposed) throw StateError('Spool disposed');
      for (
        var offset = 0;
        offset < bytes.length;
        offset += ExperimentalStreamEncryption.maxChunkBytes
      ) {
        if (_disposed) throw StateError('Spool disposed');
        final end = (offset + ExperimentalStreamEncryption.maxChunkBytes).clamp(
          0,
          bytes.length,
        );
        yield Uint8List.fromList(bytes.sublist(offset, end));
      }
    }
  }

  Future<int> length() async {
    if (_disposed) throw StateError('Spool disposed');
    return _file.length();
  }

  /// Multiple callers observe the same cleanup result, including failures.
  Future<void> dispose() {
    _disposed = true;
    return _disposal ??= _removeDirectory();
  }

  Future<void> _removeDirectory() async {
    if (await _directory.exists()) await _directory.delete(recursive: true);
  }
}
