import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';

void main() {
  test(
    'malformed metadata never exposes source names through parser diagnostics',
    () {
      const marker = 'private-generated-source-name';
      final bytes = Uint8List.fromList(utf8.encode('{"sourceName":"$marker"'));
      try {
        ExperimentalDocumentFileMetadata.decode(bytes);
        fail('Malformed metadata accepted');
      } on FormatException catch (error) {
        expect(error.source, isNull);
        expect(error.toString(), isNot(contains(marker)));
      }
    },
  );
  ExperimentalDocumentFileMetadata make({
    String name = 'Fictional policy.pdf',
    String mime = 'application/pdf',
    DateTime? time,
  }) => ExperimentalDocumentFileMetadata(
    sourceName: name,
    declaredMediaType: mime,
    importedAtUtc: time ?? DateTime.utc(2026, 11, 11),
  );
  test(
    'bounded source facts round trip without becoming trusted content or paths',
    () {
      final value = make(name: 'परिवार दस्तावेज़.pdf');
      final encoded = value.encode(),
          decoded = ExperimentalDocumentFileMetadata.decode(value.encode());
      expect(decoded.sourceName, value.sourceName);
      expect(decoded.declaredMediaType, 'application/pdf');
      expect(decoded.importedAtUtc, value.importedAtUtc);
      expect(encoded.length, lessThanOrEqualTo(2048));
    },
  );
  test(
    'constructor normalizes input but decoder requires canonical metadata',
    () {
      final value = make(name: '  example.png  ', mime: ' IMAGE/PNG ');
      expect(value.sourceName, 'example.png');
      expect(value.declaredMediaType, 'image/png');
      final raw =
          jsonDecode(utf8.decode(value.encode())) as Map<String, dynamic>;
      raw['declaredMediaType'] = 'IMAGE/PNG';
      expect(
        () => ExperimentalDocumentFileMetadata.decode(
          Uint8List.fromList(utf8.encode(jsonEncode(raw))),
        ),
        throwsFormatException,
      );
    },
  );
  for (final name in [
    '',
    'x\ny',
    'x\u0000y',
    'x\u007fy',
    'x' * 256,
    String.fromCharCode(0xD800),
  ]) {
    test('invalid source display name is rejected: ${name.length} units', () {
      expect(() => make(name: name), throwsArgumentError);
    });
  }
  for (final mime in [
    '',
    'image',
    'image/',
    '/png',
    'image/*',
    'image/png; charset=utf-8',
    'image/😃',
    'a/' + 'x' * 126,
  ]) {
    test('invalid declared media type is rejected: $mime', () {
      expect(() => make(mime: mime), throwsArgumentError);
    });
  }
  test(
    'invalid timestamp and encoding/schema refuse without rewriting input',
    () {
      expect(() => make(time: DateTime(2026)), throwsArgumentError);
      expect(
        () => make(time: DateTime.fromMillisecondsSinceEpoch(-1, isUtc: true)),
        throwsArgumentError,
      );
      for (final bytes in [
        Uint8List(0),
        Uint8List(2049),
        Uint8List.fromList([255]),
        Uint8List.fromList(utf8.encode('{"version":2}')),
      ]) {
        final before = Uint8List.fromList(bytes);
        expect(
          () => ExperimentalDocumentFileMetadata.decode(bytes),
          throwsFormatException,
        );
        expect(bytes, before);
      }
    },
  );
  test(
    'duplicate or unknown JSON fields and alternate encodings are rejected',
    () {
      final encoded = utf8.decode(make().encode());
      for (final text in [
        ' $encoded',
        encoded.replaceFirst('{', '{"version":1,'),
        encoded.replaceFirst('{', '{"extra":true,'),
      ]) {
        expect(
          () => ExperimentalDocumentFileMetadata.decode(
            Uint8List.fromList(utf8.encode(text)),
          ),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'custom document type accepts Indian scripts and rejects invalid names',
    () {
      expect(
        experimentalDocumentTypeName('  Rental agreement  '),
        'Rental agreement',
      );
      expect(experimentalDocumentTypeName('വീട്ടുവാടക'), 'വീട്ടുവാടക');
      for (final name in ['', 'x' * 81, 'x\ny', String.fromCharCode(0xD800)]) {
        expect(() => experimentalDocumentTypeName(name), throwsArgumentError);
      }
    },
  );
}
