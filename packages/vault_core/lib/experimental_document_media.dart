/// Bounded source-header preflight, not a decoder, malware scanner or proof
/// that the complete image/PDF is valid. Platform rendering remains isolated.
library;

import 'dart:typed_data';

/// Constant, input-free user guidance; does not disclose a path/header/name.
final class ExperimentalDocumentMediaRejected extends FormatException {
  const ExperimentalDocumentMediaRejected()
    : super('Select a PDF, JPEG or PNG with a complete file header');
}

enum ExperimentalDocumentMedia {
  jpeg('image/jpeg'),
  png('image/png'),
  pdf('application/pdf');

  const ExperimentalDocumentMedia(this.mimeType);
  final String mimeType;
}

final class ExperimentalDocumentMediaPreflight {
  ExperimentalDocumentMediaPreflight._();
  static const maxChunkBytes = 65536;
  static const _prefixBytes = 8;

  static ExperimentalDocumentMedia _identify(Uint8List prefix) {
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (prefix[0] == 255 && prefix[1] == 216 && prefix[2] == 255) {
      return ExperimentalDocumentMedia.jpeg;
    }
    var isPng = true;
    for (var i = 0; i < _prefixBytes; i++) {
      if (prefix[i] != png[i]) isPng = false;
    }
    if (isPng) {
      return ExperimentalDocumentMedia.png;
    }
    if (prefix[0] == 37 &&
        prefix[1] == 80 &&
        prefix[2] == 68 &&
        prefix[3] == 70 &&
        prefix[4] == 45 &&
        (prefix[5] == 49 || prefix[5] == 50) &&
        prefix[6] == 46 &&
        prefix[7] >= 48 &&
        prefix[7] <= 57) {
      return ExperimentalDocumentMedia.pdf;
    }
    throw const ExperimentalDocumentMediaRejected();
  }

  /// One source subscription, <=8 bytes retained across fragments, no source
  /// paths or filename/MIME trust. No bytes leave before a supported header.
  /// Output chunks are owned snapshots; input arrays are never modified.
  /// The encrypted import still enforces total size, complete authentication,
  /// lifecycle and publication. A recognized header alone admits none of those.
  static Stream<Uint8List> check(
    Stream<Uint8List> source, {
    void Function(ExperimentalDocumentMedia media)? onIdentified,
  }) async* {
    final prefix = Uint8List(_prefixBytes);
    var prefixLength = 0, identified = false;
    try {
      await for (final chunk in source) {
        if (chunk.isEmpty || chunk.length > maxChunkBytes) {
          throw const FormatException('Document source chunk bounds');
        }
        if (identified) {
          yield Uint8List.fromList(chunk);
          continue;
        }
        final needed = _prefixBytes - prefixLength;
        final take = chunk.length < needed ? chunk.length : needed;
        prefix.setRange(prefixLength, prefixLength + take, chunk);
        prefixLength += take;
        if (prefixLength != _prefixBytes) continue;
        final media = _identify(prefix);
        // A synchronous hint-policy refusal must precede any body snapshot.
        onIdentified?.call(media);
        // Freeze the rest before yielding the prefix: the upstream array may
        // be reused/mutated while this asynchronous generator is suspended.
        final tail = take < chunk.length
            ? Uint8List.fromList(Uint8List.sublistView(chunk, take))
            : null;
        identified = true;
        yield Uint8List.fromList(prefix);
        if (tail != null) yield tail;
      }
      if (!identified) {
        throw const ExperimentalDocumentMediaRejected();
      }
    } finally {
      prefix.fillRange(0, prefix.length, 0);
    }
  }
}
