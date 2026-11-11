/// Suggestions for a system save dialog, never paths or content verification.
library;

import 'dart:convert';

import 'experimental_document_file_metadata.dart';

final class ExperimentalOriginalFileHint {
  ExperimentalOriginalFileHint._(this.displayName, this.mediaType);

  /// Unknown or conflicting source facts use a neutral binary suggestion.
  /// Only matching PDF/JPEG/PNG name and MIME hints retain a familiar suffix.
  /// This does not validate the file or authorize opening it in another app.
  factory ExperimentalOriginalFileHint.fromMetadata(
    ExperimentalDocumentFileMetadata? metadata,
  ) {
    final source = metadata?.sourceName.split(RegExp(r'[/\\]')).last ?? '';
    final dot = source.lastIndexOf('.');
    final suffix = dot > 0 ? source.substring(dot + 1).toLowerCase() : '';
    final declared = metadata?.declaredMediaType;
    final (media, extension) = switch ((declared, suffix)) {
      ('application/pdf', 'pdf') => ('application/pdf', 'pdf'),
      ('image/png', 'png') => ('image/png', 'png'),
      ('image/jpeg', 'jpg' || 'jpeg') => ('image/jpeg', 'jpg'),
      _ => ('application/octet-stream', 'bin'),
    };
    final rawStem = dot > 0 ? source.substring(0, dot) : source;
    final stem = String.fromCharCodes([
      for (final rune in rawStem.runes)
        if (_unsafe(rune)) 95 else rune,
    ]).replaceAll(RegExp(r'\s+'), ' ').trim();
    var bounded = '';
    for (final rune in stem.runes) {
      final next = bounded + String.fromCharCode(rune);
      // Leave room for reserved-device-name prefix and final suffix.
      if (next.runes.length > 64 || utf8.encode(next).length > 140) break;
      bounded = next;
    }
    bounded = bounded.trim();
    if (bounded.isEmpty || !bounded.runes.any((r) => r != 95 && r != 32)) {
      bounded = 'DocSafe-document';
    }
    if (RegExp(
      r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])$',
      caseSensitive: false,
    ).hasMatch(bounded)) {
      bounded = 'DocSafe_$bounded';
    }
    return ExperimentalOriginalFileHint._('$bounded.$extension', media);
  }

  static bool _unsafe(int r) =>
      r < 32 ||
      (r >= 127 && r <= 159) ||
      '.<>:"/\\|?*'.runes.contains(r) ||
      r == 0xad ||
      r == 0x34f ||
      r == 0x61c ||
      r == 0x6dd ||
      r == 0x70f ||
      r == 0x8e2 ||
      r == 0x180e ||
      (r >= 0x600 && r <= 0x605) ||
      (r >= 0x890 && r <= 0x891) ||
      (r >= 0x2000 && r <= 0x200f) ||
      (r >= 0x2028 && r <= 0x202f) ||
      (r >= 0x205f && r <= 0x206f) ||
      (r >= 0xfe00 && r <= 0xfe0f) ||
      r == 0xfeff ||
      (r >= 0xfff9 && r <= 0xfffb) ||
      r == 0x110bd ||
      r == 0x110cd ||
      (r >= 0x13430 && r <= 0x1345f) ||
      (r >= 0x1bca0 && r <= 0x1bca3) ||
      (r >= 0x1d173 && r <= 0x1d17a) ||
      (r >= 0xe0000 && r <= 0xe0fff);

  final String displayName, mediaType;
}
