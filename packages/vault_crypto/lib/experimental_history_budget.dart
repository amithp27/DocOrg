/// Mutation resource policy, not a complete retained-backup health proof.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_retained_history.dart';
import 'experimental_backup_archive.dart';
import 'experimental_backup_inventory.dart';
import 'experimental_wallet_catalog.dart';

final class ExperimentalHistoryCapacityReached implements Exception {
  const ExperimentalHistoryCapacityReached();
  @override
  String toString() =>
      'Wallet history needs a storage upgrade; existing files kept';
}

/// Resource facts only, never payload health, rollback freshness or publication
/// authority. Legacy anchors remain explicitly incomplete. Archive aggregate
/// counts catalog-bundle + payload objects; bootstrap wrapper is outside it.
final class ExperimentalMutationBudget {
  ExperimentalMutationBudget._(
    this.snapshotCount,
    this.catalogBundleBytes,
    this.payloadBytes,
    this.payloadCount,
    this.completeHistory,
    this._occupied,
  );
  final int snapshotCount, catalogBundleBytes, payloadBytes, payloadCount;
  final bool completeHistory;
  final Set<String> _occupied;
  Set<String> get occupiedIdentities => _occupied;
  bool containsIdentity(Uint8List id) => _occupied.contains(
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
  );
  int remainingCiphertextBytes({
    required int catalogBytes,
    int newPayloads = 0,
  }) {
    if (catalogBytes < 95 ||
        catalogBytes >
            ExperimentalWalletCatalogSession.maxPlaintextBytes + 93 ||
        newPayloads < 0)
      throw ArgumentError('Mutation resource bounds');
    final remaining =
        ExperimentalBackupArchive.maxAggregateBytes -
        payloadBytes -
        catalogBundleBytes -
        ExperimentalWalletCatalogSession.headBytes -
        4 -
        catalogBytes;
    if (snapshotCount >= ExperimentalRetainedCut.maxSnapshots ||
        remaining < 0 ||
        payloadCount + newPayloads > ExperimentalBackupInventory.maxEntries - 2)
      throw const ExperimentalHistoryCapacityReached();
    return remaining;
  }
}

/// Prove room for ONE more snapshot before consuming an import or staging a
/// metadata/key-registration write. Caller holds the exclusive immutable store
/// lease and owns the borrowed root/revocation. No derived key survives an await.
/// Legacy ancestry remains legacy: this guard neither invents genesis nor claims
/// complete recoverability. Full export still verifies every dependency/payload.
Future<ExperimentalMutationBudget> requireExperimentalHistoryCapacity({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required Uint8List head,
  required Stream<Uint8List> Function(Uint8List id) readObject,
  required void Function() checkActive,
  void Function(void Function()? revoke)? registerKeyRevocation,
}) async {
  if (head.length != ExperimentalWalletCatalogSession.headBytes ||
      vaultId.length != 16)
    throw ArgumentError('History budget context bounds');
  var cursor = Uint8List.fromList(head),
      count = 0,
      bundleBytes = 7,
      payloadBytes = 0;
  final vault = Uint8List.fromList(vaultId),
      catalogs = <String>{},
      snapshots = <String>{},
      recoveryIds = <String>{},
      occupied = <String>{},
      payloads = <String, ExperimentalBackupEntry>{};
  ExperimentalWalletCatalogSession? keys;
  var active = true;
  String hex(Uint8List value) =>
      value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  void check() {
    checkActive();
    if (!active) throw StateError('Mutation budget revoked');
  }

  void revoke() {
    active = false;
    keys?.close();
  }

  void closeKeys() {
    keys?.close();
    keys = null;
  }

  try {
    registerKeyRevocation?.call(revoke);
    check();
    occupied.add(hex(vault));
    while (true) {
      check();
      keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vault,
      );
      late Uint8List catalogId;
      try {
        final selected = keys!.openHead(cursor);
        catalogId = selected.catalogId;
        if (payloads.containsKey(hex(catalogId)) ||
            recoveryIds.contains(hex(catalogId)) ||
            !catalogs.add(hex(catalogId)) ||
            !snapshots.add(hex(selected.snapshotId)))
          throw const FormatException(
            'Repeated/colliding history budget revision',
          );
        occupied
          ..add(hex(catalogId))
          ..add(hex(selected.snapshotId));
      } finally {
        closeKeys();
      }
      // No derived session survives provider IO. The complete metadata parser
      // validates references/keys, but NO historical payload bytes are read.
      final bytes = BytesBuilder();
      await for (final part in readObject(catalogId)) {
        check();
        if (part.isEmpty ||
            part.length > 65536 ||
            bytes.length + part.length >
                ExperimentalWalletCatalogSession.maxPlaintextBytes + 93)
          throw const FormatException('History budget catalog bounds');
        bytes.add(part);
      }
      check();
      final encoded = bytes.takeBytes();
      keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vault,
      );
      Uint8List? parent;
      late bool legacy;
      try {
        final opened = keys!.openCatalog(keys!.openHead(cursor), encoded);
        legacy = !keys!.tracksHistory(opened);
        parent = keys!.parentHead(opened);
        final registry = keys!.recovery(opened);
        if (registry != null)
          for (final entry in registry.entries) {
            final id = hex(entry.envelopeId);
            if (catalogs.contains(id) || payloads.containsKey(id))
              throw const FormatException('Recovery resource collision');
            recoveryIds.add(id);
            occupied.add(id);
          }
        for (final doc in keys!.documents(opened)) {
          occupied.add(hex(doc.documentId));
          for (final asset in doc.assets) {
            final id = hex(asset.payloadId), old = payloads[id];
            if (catalogs.contains(id) || recoveryIds.contains(id))
              throw const FormatException('Payload resource collision');
            if (old != null &&
                (old.length != asset.ciphertextBytes ||
                    !sodium.memcmp(old.digest, asset.digest)))
              throw const FormatException(
                'Conflicting retained payload resource',
              );
            if (old == null) {
              payloads[id] = ExperimentalBackupEntry(
                id: asset.payloadId,
                kind: 3,
                length: asset.ciphertextBytes,
                digest: asset.digest,
              );
              payloadBytes += asset.ciphertextBytes;
            }
            occupied.add(id);
          }
        }
      } finally {
        closeKeys();
      }
      check();
      bundleBytes +=
          ExperimentalWalletCatalogSession.headBytes + 4 + encoded.length;
      if (++count >= ExperimentalRetainedCut.maxSnapshots ||
          payloads.length > ExperimentalBackupInventory.maxEntries - 2 ||
          payloadBytes + bundleBytes >
              ExperimentalBackupArchive.maxAggregateBytes)
        throw const ExperimentalHistoryCapacityReached();
      if (legacy || parent == null)
        return ExperimentalMutationBudget._(
          count,
          bundleBytes,
          payloadBytes,
          payloads.length,
          !legacy,
          Set.unmodifiable(occupied),
        );
      cursor = parent;
    }
  } finally {
    var released = false;
    try {
      revoke();
      released = true;
    } finally {
      if (released) registerKeyRevocation?.call(null);
    }
  }
}
