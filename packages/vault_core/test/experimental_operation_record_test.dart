import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_import_operation.dart';
import 'package:vault_core/experimental_operation_record.dart';

void main() {
  Uint8List id(int value) => Uint8List(16)..[15] = value;
  ExperimentalOperationRecord record({int bytes = 65536}) =>
      ExperimentalOperationRecord(
        operationId: id(1),
        payloadId: id(2),
        state: ExperimentalImportState.verified,
        ciphertextBytes: bytes,
        ciphertextDigest: Uint8List(32),
      );

  test('synthetic operation record has a bounded fixed-width roundtrip', () {
    final encoded = record().encode();
    expect(encoded.length, ExperimentalOperationRecord.encodedBytes);
    expect(encoded.sublist(0, 6), [0x44, 0x53, 0x4a, 0x52, 2, 1]);
    expect(encoded.sublist(38, 42), [0, 1, 0, 0]);
    final decoded = ExperimentalOperationRecord.decode(encoded);
    encoded.fillRange(6, 38, 0);
    expect(decoded.operationId, id(1));
    expect(decoded.payloadId, id(2));
    expect(decoded.ciphertextBytes, 65536);
    expect(decoded.ciphertextDigest, Uint8List(32));
    decoded.ciphertextDigest[0] = 9;
    expect(decoded.ciphertextDigest[0], 0);
    final copy = decoded.operationId..fillRange(0, 16, 0);
    expect(copy, isNot(decoded.operationId));
  });

  test('synthetic operation record rejects malformed headers and lengths', () {
    final encoded = record().encode();
    for (var i = 0; i < encoded.length; i++) {
      expect(
        () => ExperimentalOperationRecord.decode(
          Uint8List.sublistView(encoded, 0, i),
        ),
        throwsFormatException,
      );
    }
    expect(
      () => ExperimentalOperationRecord.decode(Uint8List(encoded.length + 1)),
      throwsFormatException,
    );
    for (final index in [0, 4, 5]) {
      final altered = Uint8List.fromList(encoded)..[index] = 255;
      expect(
        () => ExperimentalOperationRecord.decode(altered),
        throwsFormatException,
      );
    }
    expect(() => record(bytes: 0), throwsFormatException);
    expect(
      () => record(bytes: ExperimentalOperationRecord.maxBytes + 1),
      throwsFormatException,
    );
    expect(
      () => ExperimentalOperationRecord(
        operationId: Uint8List(16),
        payloadId: id(2),
        state: ExperimentalImportState.staging,
        ciphertextBytes: 0,
        ciphertextDigest: Uint8List(32),
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalOperationRecord(
        operationId: id(1),
        payloadId: id(2),
        state: ExperimentalImportState.verified,
        ciphertextBytes: 1,
        ciphertextDigest: Uint8List(31),
      ),
      throwsFormatException,
    );
  });
}
