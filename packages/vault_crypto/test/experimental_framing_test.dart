import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_framing.dart';

void main() {
  List<Uint8List> sample() => [
    Uint8List.fromList(List.generate(24, (i) => i)),
    Uint8List.fromList(List.generate(20, (i) => 0x80 + i)),
  ];

  test('fixed big-endian framing vector and independent decoded copies', () {
    final original = sample();
    final encoded = ExperimentalCiphertextFraming.encode(original);
    final hex = encoded.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    expect(
      hex,
      '44534652010002'
      '00000018'
      '000102030405060708090a0b0c0d0e0f1011121314151617'
      '00000014'
      '808182838485868788898a8b8c8d8e8f90919293',
    );
    final decoded = ExperimentalCiphertextFraming.decode(encoded);
    expect(decoded, original);
    encoded[11] ^= 1;
    original[1][0] ^= 1;
    expect(decoded[0][0], 0);
    expect(decoded[1][0], 0x80);
  });

  test(
    'rejects malformed, truncated, oversized and noncanonical structures',
    () {
      final encoded = ExperimentalCiphertextFraming.encode(sample());
      for (var length = 0; length < encoded.length; length++) {
        expect(
          () => ExperimentalCiphertextFraming.decode(
            Uint8List.sublistView(encoded, 0, length),
          ),
          throwsFormatException,
        );
      }
      for (final index in [0, 4]) {
        final altered = Uint8List.fromList(encoded)..[index] ^= 1;
        expect(
          () => ExperimentalCiphertextFraming.decode(altered),
          throwsFormatException,
        );
      }
      for (final count in [0, 1, 65535]) {
        final altered = Uint8List.fromList(encoded);
        ByteData.sublistView(altered).setUint16(5, count, Endian.big);
        expect(
          () => ExperimentalCiphertextFraming.decode(altered),
          throwsFormatException,
        );
      }
      for (final length in [0, 23, 25, 0xffffffff]) {
        final altered = Uint8List.fromList(encoded);
        ByteData.sublistView(altered).setUint32(7, length, Endian.big);
        expect(
          () => ExperimentalCiphertextFraming.decode(altered),
          throwsFormatException,
        );
      }
      for (final length in [0, 16, 65554, 0xffffffff]) {
        final altered = Uint8List.fromList(encoded);
        ByteData.sublistView(altered).setUint32(35, length, Endian.big);
        expect(
          () => ExperimentalCiphertextFraming.decode(altered),
          throwsFormatException,
        );
      }
      expect(
        () => ExperimentalCiphertextFraming.decode(
          Uint8List.fromList([...encoded, 0]),
        ),
        throwsFormatException,
      );
      expect(
        () => ExperimentalCiphertextFraming.encode([Uint8List(24)]),
        throwsArgumentError,
      );
      expect(
        () => ExperimentalCiphertextFraming.encode([
          Uint8List(23),
          Uint8List(17),
        ]),
        throwsArgumentError,
      );
      expect(
        () => ExperimentalCiphertextFraming.encode([
          Uint8List(24),
          Uint8List(16),
        ]),
        throwsArgumentError,
      );
      expect(
        () => ExperimentalCiphertextFraming.encode([
          Uint8List(24),
          Uint8List(65554),
        ]),
        throwsArgumentError,
      );
    },
  );

  test('accepts offset views and handles maximum declared plaintext bound', () {
    final encoded = ExperimentalCiphertextFraming.encode(sample());
    final storage = Uint8List(encoded.length + 10)
      ..setRange(5, 5 + encoded.length, encoded);
    expect(
      ExperimentalCiphertextFraming.decode(
        Uint8List.sublistView(storage, 5, 5 + encoded.length),
      ),
      sample(),
    );
    final frames = [
      Uint8List(24),
      ...List.generate(400, (_) => Uint8List(65536 + 17)),
    ];
    final max = ExperimentalCiphertextFraming.encode(frames);
    expect(ExperimentalCiphertextFraming.decode(max).length, 401);
    frames.add(Uint8List(18));
    expect(
      () => ExperimentalCiphertextFraming.encode(frames),
      throwsArgumentError,
    );
  });
}
