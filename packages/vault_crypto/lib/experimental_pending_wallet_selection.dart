/// Untrusted pending CREATE/RESTORE review hint. Never authentication,
/// publication proof, migration lineage or permission to select a wallet.
library;

import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

enum ExperimentalPendingWalletSelectionKind { create, restore }

final class ExperimentalUnsupportedPendingWalletSelectionFormat
    implements Exception {
  const ExperimentalUnsupportedPendingWalletSelectionFormat();
  @override
  String toString() => 'Unsupported pending wallet selection; preserve wallets';
}

/// Fixed canonical key-free bytes. A forged hint may request bounded review only.
/// Authenticate enrollment/root/full closure and obtain explicit confirmation
/// before publishing a preference. Do not inherit old migration guards.
final class ExperimentalPendingWalletSelection {
  ExperimentalPendingWalletSelection({
    required this.kind,
    required Uint8List operationId,
    required Uint8List locator,
    required Uint8List storeId,
    required Uint8List enrollmentSha256,
    required Uint8List verifiedHeadSha256,
    required Uint8List observedSelectionSha256,
  }) : _operation = _field(operationId, 16),
       _locator = _field(locator, 16),
       _store = _field(storeId, 16),
       _enrollment = _field(enrollmentSha256, 32),
       _head = _field(verifiedHeadSha256, 32),
       _previous = _field(observedSelectionSha256, 32);
  static const encodedBytes = 152;
  static const _magic = [68, 83, 87, 80]; // DSWP
  final ExperimentalPendingWalletSelectionKind kind;
  final Uint8List _operation, _locator, _store, _enrollment, _head, _previous;
  static Uint8List _field(Uint8List bytes, int length) {
    if (bytes.length != length || bytes.every((b) => b == 0))
      throw ArgumentError('Pending selection identity/digest bounds');
    return Uint8List.fromList(bytes);
  }

  Uint8List get operationId => Uint8List.fromList(_operation);
  Uint8List get locator => Uint8List.fromList(_locator);
  Uint8List get storeId => Uint8List.fromList(_store);
  Uint8List get enrollmentSha256 => Uint8List.fromList(_enrollment);
  Uint8List get verifiedHeadSha256 => Uint8List.fromList(_head);
  Uint8List get observedSelectionSha256 => Uint8List.fromList(_previous);

  /// Absence hashes the empty byte sequence; it is never an all-zero sentinel.
  static Uint8List observedSelectionDigest(Uint8List? bytes) =>
      Uint8List.fromList(crypto.sha256.convert(bytes ?? const <int>[]).bytes);
  Uint8List encode() => Uint8List(encodedBytes)
    ..setRange(0, 4, _magic)
    ..[4] = 1
    ..[5] = kind.index + 1
    ..setRange(8, 24, _operation)
    ..setRange(24, 40, _locator)
    ..setRange(40, 56, _store)
    ..setRange(56, 88, _enrollment)
    ..setRange(88, 120, _head)
    ..setRange(120, 152, _previous);
  static ExperimentalPendingWalletSelection decode(Uint8List bytes) {
    if (bytes.length < 5 ||
        !_magic.asMap().entries.every((e) => bytes[e.key] == e.value))
      throw const FormatException('Pending selection domain/bounds');
    if (bytes[4] != 1)
      throw const ExperimentalUnsupportedPendingWalletSelectionFormat();
    if (bytes.length != encodedBytes ||
        bytes[5] < 1 ||
        bytes[5] > 2 ||
        bytes[6] != 0 ||
        bytes[7] != 0)
      throw const FormatException('Pending selection canonical bounds');
    try {
      return ExperimentalPendingWalletSelection(
        kind: ExperimentalPendingWalletSelectionKind.values[bytes[5] - 1],
        operationId: Uint8List.sublistView(bytes, 8, 24),
        locator: Uint8List.sublistView(bytes, 24, 40),
        storeId: Uint8List.sublistView(bytes, 40, 56),
        enrollmentSha256: Uint8List.sublistView(bytes, 56, 88),
        verifiedHeadSha256: Uint8List.sublistView(bytes, 88, 120),
        observedSelectionSha256: Uint8List.sublistView(bytes, 120, 152),
      );
    } on ArgumentError {
      throw const FormatException('Pending selection zero identity/digest');
    }
  }
}
