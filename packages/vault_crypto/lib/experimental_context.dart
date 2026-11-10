/// Experimental payload authentication context. Not an admitted wire format.
///
/// Fixed-width fields prevent concatenation ambiguity and are portable to JS.
/// Identifiers are opaque 16-byte values, not user-supplied names or secrets.
/// No persistence or production compatibility is promised for this candidate.
library;

import 'dart:typed_data';

final class ExperimentalPayloadContext {
  ExperimentalPayloadContext({
    required Uint8List vaultId,
    required Uint8List documentId,
    required Uint8List payloadId,
  }) : _vaultId = _copyId(vaultId),
       _documentId = _copyId(documentId),
       _payloadId = _copyId(payloadId);

  final Uint8List _vaultId;
  final Uint8List _documentId;
  final Uint8List _payloadId;

  Uint8List get vaultId => Uint8List.fromList(_vaultId);
  Uint8List get payloadId => Uint8List.fromList(_payloadId);

  static Uint8List _copyId(Uint8List value) {
    if (value.length != 16) {
      throw ArgumentError('Identifiers must be exactly 16 bytes');
    }
    return Uint8List.fromList(value);
  }

  /// Magic, context version, suite, payload purpose, then three fixed IDs.
  /// These constants are test candidates, not a frozen registry.
  Uint8List encode() => Uint8List.fromList([
    0x44, 0x53, 0x43, 0x58, // DSCX domain separator
    1, // candidate context version
    1, // candidate suite: XChaCha20-Poly1305 secretstream
    1, // candidate purpose: original document payload
    ..._vaultId,
    ..._documentId,
    ..._payloadId,
  ]);
}
