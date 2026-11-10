/// Synthetic bounded record parsing proof. This format is NOT authenticated,
/// durable or approved. Never use decoded records to publish or delete files.
library;

import 'dart:typed_data';

import 'experimental_import_operation.dart';

final class ExperimentalOperationRecord {
  ExperimentalOperationRecord({
    required Uint8List operationId,
    required Uint8List payloadId,
    required this.state,
    required this.ciphertextBytes,
    required Uint8List ciphertextDigest,
  }) : _operationId = Uint8List.fromList(operationId),
       _payloadId = Uint8List.fromList(payloadId),
       _ciphertextDigest = Uint8List.fromList(ciphertextDigest) {
    if (operationId.length != 16 ||
        payloadId.length != 16 ||
        ciphertextDigest.length != 32 ||
        operationId.every((v) => v == 0) ||
        payloadId.every((v) => v == 0)) {
      throw const FormatException('Invalid synthetic record identity');
    }
    if (ciphertextBytes < 0 ||
        ciphertextBytes > maxBytes ||
        (ciphertextBytes == 0 &&
            state != ExperimentalImportState.staging &&
            state != ExperimentalImportState.abandoned)) {
      throw const FormatException('Invalid synthetic record length');
    }
  }

  static const maxBytes = 101 * 1024 * 1024;
  static const encodedBytes = 74;
  final Uint8List _operationId, _payloadId, _ciphertextDigest;
  final ExperimentalImportState state;
  final int ciphertextBytes;

  Uint8List get operationId => Uint8List.fromList(_operationId);
  Uint8List get payloadId => Uint8List.fromList(_payloadId);
  Uint8List get ciphertextDigest => Uint8List.fromList(_ciphertextDigest);

  Uint8List encode() {
    final bytes = Uint8List(encodedBytes);
    bytes.setRange(0, 4, [0x44, 0x53, 0x4a, 0x52]); // DSJR
    bytes[4] = 2;
    bytes[5] = state.index;
    bytes.setRange(6, 22, _operationId);
    bytes.setRange(22, 38, _payloadId);
    ByteData.sublistView(bytes).setUint32(38, ciphertextBytes, Endian.big);
    bytes.setRange(42, 74, _ciphertextDigest);
    return bytes;
  }

  static ExperimentalOperationRecord decode(Uint8List input) {
    if (input.length != encodedBytes ||
        input[0] != 0x44 ||
        input[1] != 0x53 ||
        input[2] != 0x4a ||
        input[3] != 0x52 ||
        input[4] != 2 ||
        input[5] >= ExperimentalImportState.values.length) {
      throw const FormatException('Invalid synthetic record header');
    }
    return ExperimentalOperationRecord(
      operationId: Uint8List.sublistView(input, 6, 22),
      payloadId: Uint8List.sublistView(input, 22, 38),
      state: ExperimentalImportState.values[input[5]],
      ciphertextBytes: ByteData.sublistView(input).getUint32(38, Endian.big),
      ciphertextDigest: Uint8List.sublistView(input, 42, 74),
    );
  }
}
