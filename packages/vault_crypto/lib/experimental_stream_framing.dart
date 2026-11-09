/// Synthetic streaming framing candidate; not an admitted storage format.
///
/// Structural parsing does not establish authenticity. Callers must use
/// [bindContext] with the same trusted context for both encryption/decryption,
/// authenticate the final stream tag, and quarantine until complete input.
library;

import 'dart:typed_data';

import 'experimental_stream_encryption.dart';

final class ExperimentalStreamFraming {
  ExperimentalStreamFraming._();
  static const List<int> _header = [0x44, 0x53, 0x53, 0x46, 1]; // DSSF v1
  static const int _headerBytes = 24;
  static const int _overheadBytes = 17;
  static const int _maxFrameBytes =
      ExperimentalStreamEncryption.maxChunkBytes + _overheadBytes;
  static const int maxInputChunkBytes = _maxFrameBytes;

  /// Bind every fixed container header byte and an unambiguous context length.
  /// Candidate context and constants require format/security review.
  static Uint8List bindContext(Uint8List context) {
    if (context.isEmpty ||
        context.length >
            ExperimentalStreamEncryption.maxContextBytes - _header.length - 2) {
      throw ArgumentError('Context length out of bounds');
    }
    final result = Uint8List(_header.length + 2 + context.length);
    result.setRange(0, _header.length, _header);
    ByteData.sublistView(result)
        .setUint16(_header.length, context.length, Endian.big);
    result.setRange(_header.length + 2, result.length, context);
    return result;
  }

  /// Incomplete output after an error/cancellation must always be discarded.
  static Stream<Uint8List> encode(Stream<Uint8List> frames) async* {
    yield Uint8List.fromList(_header);
    var count = 0;
    var plainBytes = 0;
    await for (final frame in frames) {
      count++;
      if (count > ExperimentalStreamEncryption.maxDataFrames + 1) {
        throw const FormatException('Too many frames');
      }
      if (count == 1) {
        if (frame.length != _headerBytes)
          throw const FormatException('Bad stream header size');
      } else {
        if (frame.length < _overheadBytes || frame.length > _maxFrameBytes) {
          throw const FormatException('Bad encrypted frame size');
        }
        plainBytes += frame.length - _overheadBytes;
        if (plainBytes > ExperimentalStreamEncryption.maxFileBytes)
          throw const FormatException('File too large');
      }
      // Snapshot the frame before yielding even the length to an async consumer.
      final snapshot = Uint8List.fromList(frame);
      final length = Uint8List(4);
      ByteData.sublistView(length).setUint32(0, snapshot.length, Endian.big);
      yield length;
      yield snapshot;
    }
    if (count < 2) throw const FormatException('Incomplete frame stream');
    // Zero is not a valid encrypted frame length and is the terminal marker.
    yield Uint8List(4);
  }

  /// Parses arbitrary splits into bounded frames, rejecting trailing bytes.
  /// Input chunks are capped to prevent a source creating unbounded buffers.
  static Stream<Uint8List> decode(Stream<Uint8List> chunks) async* {
    var expected = _header.length;
    var part = Uint8List(expected);
    var filled = 0;
    var stage = 0; // header, length, frame, finished
    var count = 0;
    var plainBytes = 0;
    await for (final chunk in chunks) {
      if (chunk.isEmpty || chunk.length > maxInputChunkBytes) {
        throw const FormatException('Input chunk size out of bounds');
      }
      var cursor = 0;
      while (cursor < chunk.length) {
        if (stage == 3) throw const FormatException('Trailing bytes');
        final remaining = expected - filled;
        final take = (chunk.length - cursor < remaining)
            ? chunk.length - cursor
            : remaining;
        part.setRange(filled, filled + take, chunk, cursor);
        cursor += take;
        filled += take;
        if (filled != expected) continue;
        if (stage == 0) {
          for (var i = 0; i < _header.length; i++) {
            if (part[i] != _header[i])
              throw const FormatException('Unsupported format');
          }
          stage = 1;
          expected = 4;
        } else if (stage == 1) {
          final length = ByteData.sublistView(part).getUint32(0, Endian.big);
          if (length == 0) {
            if (count < 2) throw const FormatException('Missing frames');
            stage = 3;
            expected = 0;
          } else {
            count++;
            if (count > ExperimentalStreamEncryption.maxDataFrames + 1)
              throw const FormatException('Too many frames');
            if (count == 1) {
              if (length != _headerBytes)
                throw const FormatException('Bad stream header size');
            } else {
              if (length < _overheadBytes || length > _maxFrameBytes)
                throw const FormatException('Bad encrypted frame size');
              plainBytes += length - _overheadBytes;
              if (plainBytes > ExperimentalStreamEncryption.maxFileBytes)
                throw const FormatException('File too large');
            }
            stage = 2;
            expected = length;
          }
        } else {
          yield part;
          stage = 1;
          expected = 4;
        }
        part = Uint8List(expected);
        filled = 0;
      }
    }
    if (stage != 3) throw const FormatException('Truncated stream');
  }
}
