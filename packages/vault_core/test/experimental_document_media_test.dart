import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_media.dart';

// Header fixtures only, deliberately not complete decodable images/PDFs.
final headers = <ExperimentalDocumentMedia, List<int>>{
  ExperimentalDocumentMedia.jpeg: [255, 216, 255, 224, 0, 16, 74, 70],
  ExperimentalDocumentMedia.png: [137, 80, 78, 71, 13, 10, 26, 10],
  ExperimentalDocumentMedia.pdf: ascii.encode('%PDF-1.7'),
};

Stream<Uint8List> fragments(List<int> bytes, int width) async* {
  for (var offset = 0; offset < bytes.length; offset += width) {
    yield Uint8List.fromList(
      bytes.sublist(offset, (offset + width).clamp(0, bytes.length)),
    );
  }
}

Future<List<int>> collect(Stream<Uint8List> source) async {
  final bytes = <int>[];
  await for (final chunk in source) {
    expect(chunk.length, inInclusiveRange(1, 65536));
    bytes.addAll(chunk);
  }
  return bytes;
}

void main() {
  for (final entry in headers.entries) {
    test(
      '${entry.key.name} header is fragment independent with exact byte replay',
      () async {
        final bytes = [...entry.value, ...List.generate(257, (i) => i % 251)];
        for (final width in [1, 2, 3, 7, 8, 9, 65536]) {
          final seen = <ExperimentalDocumentMedia>[];
          expect(
            await collect(
              ExperimentalDocumentMediaPreflight.check(
                fragments(bytes, width),
                onIdentified: seen.add,
              ),
            ),
            bytes,
          );
          expect(seen, [entry.key]);
        }
      },
    );
  }

  test(
    'maximum bounded chunks preserve every byte across the prefix split',
    () async {
      final bytes = [
        ...headers.values.first,
        ...List.generate(131071, (i) => i % 251),
      ];
      expect(
        await collect(
          ExperimentalDocumentMediaPreflight.check(fragments(bytes, 65536)),
        ),
        bytes,
      );
    },
  );

  test(
    'unsupported and altered headers release no bytes or identification',
    () async {
      final invalid = <List<int>>[
        ascii.encode('<html>renamed.pdf'),
        ascii.encode('GIF89a00'),
        ascii.encode('0000ftypheic'),
        ascii.encode('%PDF-x.7'),
        ascii.encode('%PDF-1.x'),
        ascii.encode('%PDF-3.0'),
        for (var i = 0; i < 8; i++)
          [...headers[ExperimentalDocumentMedia.png]!]..[i] ^= 1,
        for (var i = 0; i < 3; i++)
          [...headers[ExperimentalDocumentMedia.jpeg]!]..[i] ^= 1,
      ];
      for (final bytes in invalid) {
        var callbacks = 0, outputs = 0;
        await expectLater(() async {
          await for (final _ in ExperimentalDocumentMediaPreflight.check(
            fragments(bytes, 1),
            onIdentified: (_) => callbacks++,
          )) {
            outputs++;
          }
        }(), throwsFormatException);
        expect(callbacks, 0);
        expect(outputs, 0);
      }
    },
  );

  test('empty and every short header refuse without output', () async {
    for (final header in headers.values) {
      for (var count = 0; count < 8; count++) {
        await expectLater(
          collect(
            ExperimentalDocumentMediaPreflight.check(
              fragments(header.take(count).toList(), 1),
            ),
          ),
          throwsFormatException,
        );
      }
    }
  });

  test('malformed empty or oversized fragments refuse before output', () async {
    for (final chunk in [Uint8List(0), Uint8List(65537)]) {
      await expectLater(
        collect(ExperimentalDocumentMediaPreflight.check(Stream.value(chunk))),
        throwsFormatException,
      );
    }
    await expectLater(
      collect(
        ExperimentalDocumentMediaPreflight.check(
          Stream.fromIterable([
            Uint8List.fromList(headers.values.first),
            Uint8List(0),
          ]),
        ),
      ),
      throwsFormatException,
    );
  });

  test('upstream error before identification releases no prefix', () async {
    var outputs = 0;
    Stream<Uint8List> broken() async* {
      yield Uint8List.fromList([255, 216]);
      throw StateError('Controlled source failure');
    }

    await expectLater(() async {
      await for (final _ in ExperimentalDocumentMediaPreflight.check(
        broken(),
      )) {
        outputs++;
      }
    }(), throwsStateError);
    expect(outputs, 0);
  });

  test(
    'upstream error after identification propagates with no success claim',
    () async {
      Stream<Uint8List> broken() async* {
        yield Uint8List.fromList(headers.values.first);
        throw StateError('Controlled later source failure');
      }

      await expectLater(
        collect(ExperimentalDocumentMediaPreflight.check(broken())),
        throwsStateError,
      );
    },
  );

  test(
    'first tail is frozen before prefix delivery and caller data is untouched',
    () async {
      final original = Uint8List.fromList([
        ...headers.values.first,
        10,
        11,
        12,
      ]);
      final expected = Uint8List.fromList(original);
      final iterator = StreamIterator(
        ExperimentalDocumentMediaPreflight.check(Stream.value(original)),
      );
      expect(await iterator.moveNext(), isTrue);
      expect(original, expected);
      final seen = [...iterator.current];
      original.fillRange(0, original.length, 99);
      while (await iterator.moveNext()) {
        seen.addAll(iterator.current);
      }
      expect(seen, expected);
      await iterator.cancel();
    },
  );

  test(
    'cancel after prefix cancels upstream without consuming another chunk',
    () async {
      var reads = 0, closed = false;
      Stream<Uint8List> source() async* {
        try {
          reads++;
          yield Uint8List.fromList(headers.values.first);
          reads++;
          yield Uint8List.fromList([1, 2, 3]);
        } finally {
          closed = true;
        }
      }

      final iterator = StreamIterator(
        ExperimentalDocumentMediaPreflight.check(source()),
      );
      expect(await iterator.moveNext(), isTrue);
      await iterator.cancel();
      expect(reads, 1);
      expect(closed, isTrue);
    },
  );

  test('a caller rejecting identification receives no source bytes', () async {
    var outputs = 0;
    await expectLater(() async {
      await for (final _ in ExperimentalDocumentMediaPreflight.check(
        Stream.value(
          Uint8List.fromList([
            ...headers.values.first,
            ...List.filled(65528, 17),
          ]),
        ),
        onIdentified: (_) => throw StateError('Controlled review rejection'),
      )) {
        outputs++;
      }
    }(), throwsStateError);
    expect(outputs, 0);
  });
}
