// Public generated fixture only; never use this fixed root in an application.
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:vault_crypto/experimental_wallet_selection.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
Uint8List digest(int n) => Uint8List(32)..[31] = n;
Future<void> main(List<String> args) async {
  if (args.length != 1)
    throw ArgumentError('Provide an existing owned fixture directory');
  final directory = Directory(args.single).resolveSymbolicLinksSync();
  final repo = File.fromUri(Platform.script).parent.parent.parent.parent.path;
  final allowed = Directory('$repo/.local/verification')
      .resolveSymbolicLinksSync();
  if (!directory.startsWith('$allowed/')) throw ArgumentError('Fixture scope');
  final sodium = await SodiumSumoInit.init();
  final root = sodium.secureCopy(
    Uint8List.fromList(List.generate(32, (i) => i + 1)),
  );
  Uint8List? previous;
  try {
    for (final kind in ExperimentalWalletSelectionKind.values) {
      final target = ExperimentalWalletSelectionTarget(
        locator: id(101),
        vaultId: id(50),
        storeId: id(151),
        enrollmentSha256: digest(2),
      );
      final bytes = ExperimentalWalletSelection.seal(
        sodium: sodium,
        rootKey: root,
        record: ExperimentalWalletSelectionRecord(
          operationId: id(kind.index + 1),
          predecessorSha256: previous == null
              ? Uint8List(32)
              : Uint8List.fromList(crypto.sha256.convert(previous).bytes),
          target: target,
          kind: kind,
          createdAtUtc: DateTime.fromMicrosecondsSinceEpoch(1, isUtc: true),
          guards: kind == ExperimentalWalletSelectionKind.create
              ? []
              : [
                  for (var i = 1; i <= 16; i++)
                    ExperimentalWalletSelectionGuard(
                      locator: id(i),
                      storeId: id(i + 20),
                      enrollmentSha256: digest(1),
                      reviewedHeadSha256: digest(2),
                    ),
                ],
        ),
        checkActive: () {},
      );
      ExperimentalWalletSelection.open(
        sodium: sodium,
        rootKey: root,
        encoded: bytes,
        expectedTarget: target,
        checkActive: () {},
      );
      final file = File('$directory/${kind.name}.bin');
      if (file.existsSync())
        throw StateError('Never replace an interop fixture');
      file.writeAsBytesSync(bytes, flush: true);
      previous = Uint8List.fromList(bytes);
      bytes.fillRange(0, bytes.length, 0);
    }
  } finally {
    root.dispose();
  }
  print('PASS_PORTABLE_SELECTION_FIXTURES kinds=3');
}
