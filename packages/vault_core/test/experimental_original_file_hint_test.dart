import 'dart:convert';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_original_file_hint.dart';

void main() {
  ExperimentalOriginalFileHint hint(
    String name, [
    String mime = 'application/pdf',
  ]) => ExperimentalOriginalFileHint.fromMetadata(
    ExperimentalDocumentFileMetadata(
      sourceName: name,
      declaredMediaType: mime,
      importedAtUtc: DateTime.utc(2026),
    ),
  );
  test(
    'matching supported hints retain readable Unicode and canonical suffix',
    () {
      expect(hint('परिवार दस्तावेज़.PDF').displayName, 'परिवार दस्तावेज़.pdf');
      expect(hint('Photo.JPEG', 'image/jpeg').displayName, 'Photo.jpg');
      expect(hint('Photo.png', 'image/png').mediaType, 'image/png');
    },
  );
  test('unknown, conflicting and active content use neutral binary hints', () {
    for (final value in [
      hint('Photo.png'),
      hint('page.html', 'text/html'),
      hint('app.apk', 'application/vnd.android.package-archive'),
      hint('no suffix'),
    ]) {
      expect(value.displayName, endsWith('.bin'));
      expect(value.mediaType, 'application/octet-stream');
    }
    expect(
      ExperimentalOriginalFileHint.fromMetadata(null).displayName,
      'DocSafe-document.bin',
    );
  });
  test(
    'source paths, dots, forbidden characters and bidi cannot form a path',
    () {
      expect(hint(r'C:\private\Family:ID.pdf').displayName, 'Family_ID.pdf');
      expect(hint('/private/../policy.exe.pdf').displayName, 'policy_exe.pdf');
      expect(hint('policy\u202Efdp.pdf').displayName, 'policy_fdp.pdf');
      expect(hint('..').displayName, 'DocSafe-document.bin');
      expect(hint('/').displayName, 'DocSafe-document.bin');
    },
  );
  test('Windows device basenames get a portable prefix', () {
    for (final name in ['CON', 'nul', 'COM1', 'LPT9']) {
      expect(hint('$name.pdf').displayName, 'DocSafe_$name.pdf');
    }
  });
  test(
    'long multibyte names are bounded without splitting Unicode scalars',
    () {
      final value = hint('${List.filled(100, '😀').join()}.pdf');
      expect(utf8.encode(value.displayName).length, lessThanOrEqualTo(160));
      expect(value.displayName.runes.length, lessThanOrEqualTo(80));
      expect(utf8.decode(utf8.encode(value.displayName)), value.displayName);
      expect(value.displayName, endsWith('.pdf'));
    },
  );
  test(
    'format controls and multiple extensions cannot hide the final suffix',
    () {
      expect(
        hint('photo\u200D.exe.png', 'image/png').displayName,
        'photo__exe.png',
      );
      expect(
        hint('photo.exe.png', 'application/octet-stream').displayName,
        'photo_exe.bin',
      );
      expect(hint('.hidden.pdf').displayName, '_hidden.pdf');
    },
  );
}
