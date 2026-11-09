import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_context.dart';

void main() {
  test('candidate bytes match independently specified fixed layout', () {
    final context = ExperimentalPayloadContext(
      vaultId: Uint8List.fromList(List.generate(16, (i) => i)),
      documentId: Uint8List.fromList(List.filled(16, 0x10)),
      payloadId: Uint8List.fromList(List.filled(16, 0xff)),
    );
    final hex = context
        .encode()
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    expect(
      hex,
      '44534358010101'
      '000102030405060708090a0b0c0d0e0f'
      '10101010101010101010101010101010'
      'ffffffffffffffffffffffffffffffff',
    );
  });
  test('rejects incorrect identifier lengths and snapshots input', () {
    final a = Uint8List(16);
    final b = Uint8List(16);
    final c = Uint8List(16);
    expect(
      () => ExperimentalPayloadContext(
        vaultId: Uint8List(15),
        documentId: b,
        payloadId: c,
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPayloadContext(
        vaultId: a,
        documentId: Uint8List(17),
        payloadId: c,
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPayloadContext(
        vaultId: a,
        documentId: b,
        payloadId: Uint8List(0),
      ),
      throwsArgumentError,
    );
    final context = ExperimentalPayloadContext(
      vaultId: a,
      documentId: b,
      payloadId: c,
    );
    final expected = context.encode();
    a[0] = 9;
    final encoded = context.encode();
    expect(encoded, expected);
    encoded[7] = 8;
    expect(context.encode(), expected);
  });
  test('each identity changes the encoded context', () {
    final ids = List.generate(3, (_) => Uint8List(16));
    Uint8List encode() => ExperimentalPayloadContext(
      vaultId: ids[0],
      documentId: ids[1],
      payloadId: ids[2],
    ).encode();
    final baseline = encode();
    for (final id in ids) {
      id[15] = 1;
      expect(encode(), isNot(baseline));
      id[15] = 0;
    }
  });
}
