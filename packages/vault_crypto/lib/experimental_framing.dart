/// Experimental ciphertext framing for synthetic interoperability tests only.
///
/// Structural decoding does not authenticate data. Never interpret it as a
/// verified document until all frames and their context pass secretstream
/// authentication. This candidate is not a frozen wire or backup format.
library;

import 'dart:typed_data';

final class ExperimentalCiphertextFraming {
  ExperimentalCiphertextFraming._();

  static const int headerBytes = 24;
  static const int overheadBytes = 17;
  static const int maxChunkBytes = 64 * 1024;
  static const int maxPlaintextBytes = 25 * 1024 * 1024;
  static const int maxFrames = maxPlaintextBytes ~/ maxChunkBytes + 2;
  static const int _prefixBytes = 7; // four magic, one version, uint16 count
  static const int maxEncodedBytes =
      _prefixBytes +
      maxFrames * 4 +
      headerBytes +
      maxPlaintextBytes +
      (maxFrames - 1) * overheadBytes;
  static const List<int> _magic = [0x44, 0x53, 0x46, 0x52]; // DSFR

  /// The returned frames are caller-owned copies; no authenticity is implied.
  static List<Uint8List> decode(Uint8List input) {
    if (input.length < _prefixBytes || input.length > maxEncodedBytes) {
      throw const FormatException('Invalid encrypted frame container size');
    }
    for (var i = 0; i < _magic.length; i++) {
      if (input[i] != _magic[i]) throw const FormatException('Invalid magic');
    }
    if (input[4] != 1) throw const FormatException('Unsupported version');
    final bytes = ByteData.sublistView(input);
    final count = bytes.getUint16(5, Endian.big);
    if (count < 2 || count > maxFrames) {
      throw const FormatException('Frame count out of bounds');
    }
    final frames = <Uint8List>[];
    var offset = _prefixBytes;
    var plaintextBytes = 0;
    for (var i = 0; i < count; i++) {
      if (input.length - offset < 4)
        throw const FormatException('Missing frame length');
      final length = bytes.getUint32(offset, Endian.big);
      offset += 4;
      if (i == 0) {
        if (length != headerBytes)
          throw const FormatException('Invalid stream header length');
      } else {
        if (length < overheadBytes || length > maxChunkBytes + overheadBytes) {
          throw const FormatException('Frame size out of bounds');
        }
        plaintextBytes += length - overheadBytes;
        if (plaintextBytes > maxPlaintextBytes) {
          throw const FormatException('Document size out of bounds');
        }
      }
      if (length > input.length - offset)
        throw const FormatException('Truncated frame');
      frames.add(
        Uint8List.fromList(
          Uint8List.sublistView(input, offset, offset + length),
        ),
      );
      offset += length;
    }
    if (offset != input.length) throw const FormatException('Trailing bytes');
    return frames;
  }

  /// Creates canonical big-endian framing for an already encrypted frame list.
  static Uint8List encode(List<Uint8List> frames) {
    if (frames.length < 2 || frames.length > maxFrames) {
      throw ArgumentError('Frame count out of bounds');
    }
    var total = _prefixBytes;
    var plaintextBytes = 0;
    for (var i = 0; i < frames.length; i++) {
      final length = frames[i].length;
      if (i == 0) {
        if (length != headerBytes)
          throw ArgumentError('Invalid stream header length');
      } else {
        if (length < overheadBytes || length > maxChunkBytes + overheadBytes) {
          throw ArgumentError('Frame size out of bounds');
        }
        plaintextBytes += length - overheadBytes;
        if (plaintextBytes > maxPlaintextBytes)
          throw ArgumentError('Document size out of bounds');
      }
      total += 4 + length;
    }
    final output = Uint8List(total);
    output.setRange(0, 4, _magic);
    output[4] = 1;
    final bytes = ByteData.sublistView(output);
    bytes.setUint16(5, frames.length, Endian.big);
    var offset = _prefixBytes;
    for (final frame in frames) {
      bytes.setUint32(offset, frame.length, Endian.big);
      offset += 4;
      output.setRange(offset, offset + frame.length, frame);
      offset += frame.length;
    }
    return output;
  }
}
