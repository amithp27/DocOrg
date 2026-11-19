import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_pending_wallet_selection.dart';

Uint8List field(int size, int n) => Uint8List(size)..[size - 1] = n;
ExperimentalPendingWalletSelection fixture({
  ExperimentalPendingWalletSelectionKind kind =
      ExperimentalPendingWalletSelectionKind.restore,
}) => ExperimentalPendingWalletSelection(
  kind: kind,
  operationId: field(16, 1),
  locator: field(16, 2),
  storeId: field(16, 3),
  enrollmentSha256: field(32, 4),
  verifiedHeadSha256: field(32, 5),
  observedSelectionSha256:
      ExperimentalPendingWalletSelection.observedSelectionDigest(null),
);
String hex(Uint8List b) =>
    b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
void main() {
  test(
    'fixed untrusted wire layout matches independent field/empty SHA fixture',
    () {
      final encoded = fixture().encode();
      expect(encoded.length, 152);
      expect(
        hex(encoded),
        '4453575001020000'
        '00000000000000000000000000000001'
        '00000000000000000000000000000002'
        '00000000000000000000000000000003'
        '0000000000000000000000000000000000000000000000000000000000000004'
        '0000000000000000000000000000000000000000000000000000000000000005'
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      for (final kind in ExperimentalPendingWalletSelectionKind.values) {
        final bytes = fixture(kind: kind).encode();
        expect(
          ExperimentalPendingWalletSelection.decode(bytes).encode(),
          bytes,
        );
      }
    },
  );
  test(
    'construction and returned fields are defensive copies, not capabilities',
    () {
      final op = field(16, 1);
      final hint = ExperimentalPendingWalletSelection(
        kind: ExperimentalPendingWalletSelectionKind.create,
        operationId: op,
        locator: field(16, 2),
        storeId: field(16, 3),
        enrollmentSha256: field(32, 4),
        verifiedHeadSha256: field(32, 5),
        observedSelectionSha256: field(32, 6),
      );
      op[15] = 9;
      hint.operationId[15] = 8;
      expect(hint.operationId, field(16, 1));
      final bytes = hint.encode();
      final copy = ExperimentalPendingWalletSelection.decode(bytes);
      bytes.fillRange(0, bytes.length, 0);
      expect(copy.locator, field(16, 2));
    },
  );
  test('future versions fail closed independently of future length', () {
    for (final size in [152, 160]) {
      final bytes = Uint8List(size)..setRange(0, 5, [68, 83, 87, 80, 2]);
      expect(
        () => ExperimentalPendingWalletSelection.decode(bytes),
        throwsA(isA<ExperimentalUnsupportedPendingWalletSelectionFormat>()),
      );
    }
  });
  test('truncated trailing magic kind and reserved bytes refuse', () {
    for (final bytes in [
      Uint8List(0),
      fixture().encode().sublist(0, 151),
      Uint8List.fromList([...fixture().encode(), 1]),
      fixture().encode()..[0] = 0,
      fixture().encode()..[5] = 0,
      fixture().encode()..[5] = 3,
      fixture().encode()..[6] = 1,
      fixture().encode()..[7] = 1,
    ]) {
      expect(
        () => ExperimentalPendingWalletSelection.decode(bytes),
        throwsFormatException,
      );
    }
  });
  test('every identity/digest must be bounded and nonzero', () {
    for (final range in [
      (8, 24),
      (24, 40),
      (40, 56),
      (56, 88),
      (88, 120),
      (120, 152),
    ]) {
      final bytes = fixture().encode()..fillRange(range.$1, range.$2, 0);
      expect(
        () => ExperimentalPendingWalletSelection.decode(bytes),
        throwsFormatException,
      );
    }
    expect(
      () => ExperimentalPendingWalletSelection(
        kind: ExperimentalPendingWalletSelectionKind.create,
        operationId: Uint8List(15),
        locator: field(16, 2),
        storeId: field(16, 3),
        enrollmentSha256: field(32, 4),
        verifiedHeadSha256: field(32, 5),
        observedSelectionSha256: field(32, 6),
      ),
      throwsArgumentError,
    );
  });
  test('absence digest is SHA empty, distinct from any observed bytes and zero sentinel', () {
    expect(
      hex(ExperimentalPendingWalletSelection.observedSelectionDigest(null)),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
    expect(
      ExperimentalPendingWalletSelection.observedSelectionDigest(
        Uint8List.fromList([1]),
      ),
      isNot(ExperimentalPendingWalletSelection.observedSelectionDigest(null)),
    );
  });
}
