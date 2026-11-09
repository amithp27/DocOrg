import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_stream_framing.dart';

void main() {
  List<Uint8List> frames() => [Uint8List(24), Uint8List(17)];
  Stream<Uint8List> split(Uint8List bytes, int size) async* {
    for (var i = 0; i < bytes.length; i += size) {
      yield Uint8List.sublistView(bytes, i, (i + size).clamp(0, bytes.length));
    }
  }

  Future<Uint8List> wire() async {
    final chunks = await ExperimentalStreamFraming.encode(
      Stream.fromIterable(frames()),
    ).toList();
    return Uint8List.fromList(chunks.expand((x) => x).toList());
  }

  test('fixed vector and arbitrary input chunk boundaries', () async {
    final encoded = await wire();
    final hex = encoded.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    expect(
      hex,
      '4453534601'
      '00000018'
      '000000000000000000000000000000000000000000000000'
      '00000011'
      '0000000000000000000000000000000000'
      '00000000',
    );
    for (final size in [1, 2, 4, 7, 13, 100]) {
      expect(
        await ExperimentalStreamFraming.decode(split(encoded, size)).toList(),
        frames(),
      );
    }
    expect(ExperimentalStreamFraming.bindContext(Uint8List.fromList([42])), [
      0x44,
      0x53,
      0x53,
      0x46,
      1,
      0,
      1,
      42,
    ]);
    expect(
      () => ExperimentalStreamFraming.bindContext(Uint8List(0)),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalStreamFraming.bindContext(Uint8List(4090)),
      throwsArgumentError,
    );
  });
  test(
    'rejects every truncated prefix and trailing, version and length faults',
    () async {
      final encoded = await wire();
      for (var n = 0; n < encoded.length; n++) {
        await expectLater(
          ExperimentalStreamFraming.decode(
            split(Uint8List.sublistView(encoded, 0, n), 7),
          ).toList(),
          throwsFormatException,
        );
      }
      for (final offset in [0, 4]) {
        final changed = Uint8List.fromList(encoded)..[offset] ^= 1;
        await expectLater(
          ExperimentalStreamFraming.decode(split(changed, 11)).toList(),
          throwsFormatException,
        );
      }
      final overlong = Uint8List.fromList(encoded);
      ByteData.sublistView(overlong).setUint32(5, 0xffffffff, Endian.big);
      await expectLater(
        ExperimentalStreamFraming.decode(split(overlong, 11)).toList(),
        throwsFormatException,
      );
      await expectLater(
        ExperimentalStreamFraming.decode(
          split(Uint8List.fromList([...encoded, 0]), 11),
        ).toList(),
        throwsFormatException,
      );
      await expectLater(
        ExperimentalStreamFraming.decode(Stream.value(Uint8List(0))).toList(),
        throwsFormatException,
      );
      await expectLater(
        ExperimentalStreamFraming.encode(Stream.value(Uint8List(24))).toList(),
        throwsFormatException,
      );
    },
  );
}
