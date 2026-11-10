import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_plaintext_chunking.dart';

void main() {
  test('configured 250 MiB ceiling accepts the boundary and rejects one extra byte', () async {
    Stream<Uint8List> source({required bool extra}) async* {
      final block = Uint8List(65536);
      for (var i = 0; i < 4000; i++) {
        yield block;
      }
      if (extra) {
        yield Uint8List(1);
      }
    }

    var accepted = 0;
    await ExperimentalPlaintextChunking.normalize(
      source(extra: false),
      () {},
    ).forEach((part) => accepted += part.length);
    expect(accepted, 250 * 1024 * 1024);
    accepted = 0;
    await expectLater(
      ExperimentalPlaintextChunking.normalize(
        source(extra: true),
        () {},
      ).forEach((part) => accepted += part.length),
      throwsArgumentError,
    );
    expect(accepted, 250 * 1024 * 1024);
  });
  test('provider fragments preserve bytes and normalize boundaries with bounded lookahead', () async {
    var emitted = 0;
    Stream<Uint8List> source() async* {
      for (final size in [8192, 1, 57343, 9, 65536, 3]) {
        emitted++;
        yield Uint8List(size)..fillRange(0, size, emitted);
      }
    }

    final output = <Uint8List>[];
    await for (final chunk in ExperimentalPlaintextChunking.normalize(
      source(),
      () {},
    )) {
      output.add(Uint8List.fromList(chunk));
      if (output.length == 1)
        expect(emitted, 3); // No eager drain of the source.
    }
    expect(output.map((x) => x.length), [65536, 65536, 12]);
    final expected = <int>[
      for (var i = 0; i < 6; i++)
        ...List.filled([8192, 1, 57343, 9, 65536, 3][i], i + 1),
    ];
    expect(output.expand((x) => x), expected);
  });
  test('normalization rejects malformed sources and stops after lock or cancellation', () async {
    for (final input in [
      Stream.value(Uint8List(0)),
      Stream.value(Uint8List(65537)),
      Stream<Uint8List>.error(StateError('Source failed')),
    ]) {
      await expectLater(
        ExperimentalPlaintextChunking.normalize(input, () {}).drain<void>(),
        throwsA(anything),
      );
    }
    var active = true, seen = 0;
    Stream<Uint8List> source() async* {
      for (var i = 0; i < 5; i++) {
        seen++;
        yield Uint8List(65536);
      }
    }

    await expectLater(
      ExperimentalPlaintextChunking.normalize(source(), () {
        if (!active) throw StateError('Locked');
      }).forEach((_) => active = false),
      throwsStateError,
    );
    expect(seen, 1);
    seen = 0;
    await ExperimentalPlaintextChunking.normalize(
      source(),
      () {},
    ).take(1).drain<void>();
    expect(seen, 1);
    expect(
      await ExperimentalPlaintextChunking.normalize(
        const Stream<Uint8List>.empty(),
        () {},
      ).length,
      0,
    );
  });
}
