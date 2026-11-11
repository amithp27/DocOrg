/// Untrusted source facts stored only inside authenticated encrypted metadata.
/// A declared MIME/name is not content verification or permission to decode.
library;

import 'dart:convert';
import 'dart:typed_data';

String experimentalDocumentTypeName(String value) {
  final name = value.trim();
  if (!_text(name, 80, 320)) throw ArgumentError('Custom document type bounds');
  return name;
}

bool _text(String value, int runes, int bytes) {
  if (value.isEmpty ||
      value.length > runes * 2 ||
      value != value.trim() ||
      value.runes.length > runes ||
      value.runes.any((r) => r < 32 || r == 127)) {
    return false;
  }
  final encoded = utf8.encode(value);
  try {
    return encoded.length <= bytes &&
        utf8.decode(encoded, allowMalformed: false) == value;
  } finally {
    encoded.fillRange(0, encoded.length, 0);
  }
}

final class ExperimentalDocumentFileMetadata {
  ExperimentalDocumentFileMetadata({
    required String sourceName,
    required String declaredMediaType,
    required this.importedAtUtc,
  }) : sourceName = sourceName.trim(),
       declaredMediaType = declaredMediaType.trim().toLowerCase() {
    if (!_text(this.sourceName, 255, 1020) ||
        this.declaredMediaType.length > 127 ||
        !RegExp(r'^[a-z0-9][a-z0-9!#$&^_.+\-]*/[a-z0-9][a-z0-9!#$&^_.+\-]*$')
            .hasMatch(this.declaredMediaType) ||
        !importedAtUtc.isUtc ||
        importedAtUtc.millisecondsSinceEpoch < 0 ||
        importedAtUtc.millisecondsSinceEpoch > 253402300799999) {
      throw ArgumentError('Document file metadata bounds');
    }
  }
  static const maxEncodedBytes = 2048;

  /// Display text, never a path or provider URI authority.
  final String sourceName, declaredMediaType;
  final DateTime importedAtUtc;
  Uint8List encode() {
    final bytes = utf8.encode(
      jsonEncode({
        'version': 1,
        'sourceName': sourceName,
        'declaredMediaType': declaredMediaType,
        'importedAtUtc': importedAtUtc.millisecondsSinceEpoch,
      }),
    );
    if (bytes.length > maxEncodedBytes) {
      bytes.fillRange(0, bytes.length, 0);
      throw StateError('File metadata encoding bound');
    }
    return bytes;
  }

  static ExperimentalDocumentFileMetadata decode(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxEncodedBytes) {
      throw const FormatException('File metadata encoding bounds');
    }
    try {
      final value = jsonDecode(utf8.decode(bytes, allowMalformed: false));
      if (value is! Map<String, dynamic> ||
          value.length != 4 ||
          value['version'] != 1 ||
          value['sourceName'] is! String ||
          value['declaredMediaType'] is! String ||
          value['importedAtUtc'] is! int) {
        throw const FormatException('File metadata schema');
      }
      final metadata = ExperimentalDocumentFileMetadata(
        sourceName: value['sourceName'] as String,
        declaredMediaType: value['declaredMediaType'] as String,
        importedAtUtc: DateTime.fromMillisecondsSinceEpoch(
          value['importedAtUtc'] as int,
          isUtc: true,
        ),
      );
      // Reject noncanonical case/whitespace rather than silently rewrite facts.
      if (metadata.sourceName != value['sourceName'] ||
          metadata.declaredMediaType != value['declaredMediaType']) {
        throw const FormatException('Noncanonical file metadata');
      }
      final canonical = metadata.encode();
      try {
        if (bytes.length != canonical.length)
          throw const FormatException('Noncanonical file metadata');
        for (var i = 0; i < bytes.length; i++) {
          if (bytes[i] != canonical[i])
            throw const FormatException('Noncanonical file metadata');
        }
      } finally {
        canonical.fillRange(0, canonical.length, 0);
      }
      return metadata;
    } catch (_) {
      // Parser diagnostics can retain snippets of the plaintext source name.
      // Keep this public error independent of all input bytes/field values.
      throw const FormatException('File metadata fields');
    }
  }
}
