/// Mutation resource policy, not a complete retained-backup health proof.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_retained_history.dart';
import 'experimental_wallet_catalog.dart';

final class ExperimentalHistoryCapacityReached implements Exception {
  const ExperimentalHistoryCapacityReached();
  @override
  String toString() =>
      'Wallet history needs a storage upgrade; existing files kept';
}

/// Prove room for ONE more snapshot before consuming an import or staging a
/// metadata/key-registration write. Caller holds the exclusive immutable store
/// lease and owns the borrowed root/revocation. No derived key survives an await.
/// Legacy ancestry remains legacy: this guard neither invents genesis nor claims
/// complete recoverability. Full export still verifies every dependency/payload.
Future<void> requireExperimentalHistoryCapacity({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required Uint8List head,
  required Stream<Uint8List> Function(Uint8List id) readObject,
  required void Function() checkActive,
}) async {
  if (head.length != ExperimentalWalletCatalogSession.headBytes ||
      vaultId.length != 16)
    throw ArgumentError('History budget context bounds');
  var cursor = Uint8List.fromList(head), count = 0;
  final vault = Uint8List.fromList(vaultId),
      catalogs = <String>{},
      snapshots = <String>{};
  String hex(Uint8List value) =>
      value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  while (true) {
    checkActive();
    late Uint8List catalogId;
    final proof = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    try {
      final selected = proof.openHead(cursor);
      catalogId = selected.catalogId;
      if (!catalogs.add(hex(catalogId)) ||
          !snapshots.add(hex(selected.snapshotId)))
        throw const FormatException('Repeated history budget revision');
    } finally {
      proof.close();
    }
    // Head MAC keys are closed before provider/disk IO can stall or revoke.
    final bytes = BytesBuilder();
    await for (final part in readObject(catalogId)) {
      checkActive();
      if (part.isEmpty ||
          part.length > 65536 ||
          bytes.length + part.length >
              ExperimentalWalletCatalogSession.maxPlaintextBytes + 93)
        throw const FormatException('History budget catalog bounds');
      bytes.add(part);
    }
    checkActive();
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    Uint8List? parent;
    late bool legacy;
    try {
      final ancestry = keys.inspectAuthenticatedAncestry(
        keys.openHead(cursor),
        bytes.takeBytes(),
      );
      legacy = !ancestry.tracksHistory;
      parent = ancestry.parentHead;
    } finally {
      keys.close();
    }
    checkActive();
    // Count only authenticated records. Refuse another snapshot at the exact
    // reader/export bound; no source is trimmed or re-labelled as new genesis.
    if (++count >= ExperimentalRetainedCut.maxSnapshots)
      throw const ExperimentalHistoryCapacityReached();
    if (legacy || parent == null) return;
    cursor = parent;
  }
}
