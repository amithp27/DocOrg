/// Complete retained-chain transport for eligible generated wallets. A stream
/// is not a durable exported file: native sink/readback/publication admission is
/// separate. Legacy ancestry gaps refuse output; no active-snapshot fallback.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_backup_archive.dart';
import 'experimental_backup_inventory.dart';
import 'experimental_isolated_restore.dart';
import 'experimental_recovery_envelope.dart';
import 'experimental_retained_history.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';

Stream<Uint8List> writeExperimentalRetainedArchive({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalCiphertextSource store,
  required Uint8List reviewedHead,
  required SecureKey recoveryKey,
  required Uint8List envelopeId,
  required Uint8List recoveryEnvelope,
  required void Function(void Function()? revoke) registerKeyRevocation,

  /// After exact envelope/root proof, before async retained verification. Caller
  /// may dispose its borrowed key here; it is never used again by this stream.
  void Function()? onRecoveryKeyConsumed,
}) {
  // Freeze synchronously, before the lazy stream can observe caller mutations.
  final vault = Uint8List.fromList(vaultId),
      head = Uint8List.fromList(reviewedHead),
      envelopeIdentity = Uint8List.fromList(envelopeId),
      envelope = Uint8List.fromList(recoveryEnvelope);
  if (vault.length != 16 ||
      vault.every((b) => b == 0) ||
      envelopeIdentity.length != 16 ||
      envelopeIdentity.every((b) => b == 0) ||
      head.length != ExperimentalWalletCatalogSession.headBytes ||
      envelope.length != ExperimentalRecoveryEnvelope.encodedBytes ||
      recoveryKey.length != 32 ||
      rootKey.length != 32)
    throw ArgumentError('Retained export bounds');
  return _write(
    sodium: sodium,
    rootKey: rootKey,
    vault: vault,
    store: store,
    head: head,
    recoveryKey: recoveryKey,
    envelopeId: envelopeIdentity,
    envelope: envelope,
    register: registerKeyRevocation,
    onRecoveryKeyConsumed: onRecoveryKeyConsumed,
  );
}

Stream<Uint8List> _write({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vault,
  required ExperimentalCiphertextSource store,
  required Uint8List head,
  required SecureKey recoveryKey,
  required Uint8List envelopeId,
  required Uint8List envelope,
  required void Function(void Function()?) register,
  void Function()? onRecoveryKeyConsumed,
}) async* {
  var active = true;
  void Function()? child;
  SecureKey? inventoryKey;
  final previous = store.onRevoked;
  void revoke() {
    active = false;
    child?.call();
    inventoryKey?.dispose();
  }

  void nativeRevoke() {
    revoke();
    previous?.call();
  }

  void check() {
    if (!active) throw StateError('Retained export revoked');
  }

  Stream<Uint8List> parts(Uint8List bytes) async* {
    for (var i = 0; i < bytes.length; i += 65536) {
      check();
      yield Uint8List.fromList(
        bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
      );
    }
  }

  Uint8List digest(Uint8List bytes) =>
      sodium.crypto.genericHash.call(message: bytes, outLen: 32);
  try {
    register(revoke);
    store.onRevoked = nativeRevoke;
    check();
    final current = await store.readHead();
    check();
    if (current == null || !sodium.memcmp(current, head))
      throw StateError('Wallet changed before backup');
    if (rootKey.runUnlockedSync(
      (root) => recoveryKey.runUnlockedSync(
        (recovery) => sodium.memcmp(root, recovery),
      ),
    ))
      throw ArgumentError('Recovery secret must be independent');
    final recovered = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: recoveryKey,
      expectedVaultId: vault,
      expectedEnvelopeId: envelopeId,
      encoded: envelope,
    );
    try {
      if (!rootKey.runUnlockedSync(
        (root) =>
            recovered.runUnlockedSync((other) => sodium.memcmp(root, other)),
      ))
        throw const FormatException(
          'Recovery envelope belongs to another wallet',
        );
    } finally {
      recovered.dispose();
    }
    onRecoveryKeyConsumed?.call();
    check();
    final cut = await verifyExperimentalRetainedHistory(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
      head: head,
      readObject: store.readObject,
      checkActive: check,
      registerKeyRevocation: (callback) => child = callback,
    );
    check();
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    late Uint8List snapshot, catalogId;
    try {
      final opened = keys.openHead(head);
      snapshot = opened.snapshotId;
      catalogId = opened.catalogId;
      for (final record in cut.snapshots) {
        if (sodium.memcmp(keys.openHead(record.head).catalogId, envelopeId))
          throw const FormatException('Recovery/catalog identity collision');
      }
    } finally {
      keys.close();
    }
    final bundle = ExperimentalRestoreCatalogBundle.encodeRetained(
      cut.snapshots,
    );
    inventoryKey = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: 'DSINV001',
      subkeyId: BigInt.one,
      subkeyLen: 32,
    );
    final catalogEntry = ExperimentalBackupEntry(
      id: catalogId,
      kind: 2,
      length: bundle.length,
      digest: digest(bundle),
    );
    final inventory = ExperimentalBackupInventory.seal(
      sodium: sodium,
      inventoryKey: inventoryKey,
      vaultId: vault,
      snapshotId: snapshot,
      envelopeId: envelopeId,
      entries: [
        ExperimentalBackupEntry(
          id: envelopeId,
          kind: 1,
          length: envelope.length,
          digest: digest(envelope),
        ),
        catalogEntry,
        ...cut.payloads,
      ],
    );
    final latest = await store.readHead();
    check();
    if (latest == null || !sodium.memcmp(latest, head))
      throw StateError('Pinned backup head changed');
    await for (final chunk in ExperimentalBackupArchive.write(
      sodium: sodium,
      vaultId: vault,
      snapshotId: snapshot,
      envelopeId: envelopeId,
      envelope: envelope,
      inventory: inventory,
      checkActive: check,
      objects: [
        ExperimentalArchiveObject(
          entry: catalogEntry,
          openRead: () => parts(bundle),
        ),
        for (final entry in cut.payloads)
          ExperimentalArchiveObject(
            entry: entry,
            openRead: () => store.readObject(entry.id),
          ),
      ],
    )) {
      // Check at this public stream boundary too. A delegated async stream may
      // already have queued an inner event when the consumer revokes access.
      check();
      yield chunk;
      check();
    }
    check();
  } finally {
    var released = false;
    try {
      revoke();
      released = true;
    } finally {
      if (released) {
        try {
          register(null);
        } finally {
          if (identical(store.onRevoked, nativeRevoke))
            store.onRevoked = previous;
        }
      }
    }
  }
}
