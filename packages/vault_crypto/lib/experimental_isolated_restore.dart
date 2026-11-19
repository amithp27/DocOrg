/// Bounded candidate restore into a NEW, empty owned destination. Synthetic only.
/// Retained linear history is supported; durable native enrollment and production
/// admission remain separate from this portable restore engine.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_backup_archive.dart';
import 'experimental_backup_inventory.dart';
import 'experimental_recovery_envelope.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_retained_history.dart';
import 'experimental_public_recovery_envelope.dart';

/// Publication or release may have succeeded. Retain destination and reconcile
/// its authenticated head; never automatically erase or blindly retry it.
final class ExperimentalRestoreNeedsReconciliation implements Exception {
  ExperimentalRestoreNeedsReconciliation(this.fixtureId, this.cause);
  final String fixtureId;
  final Object cause;
  @override
  String toString() => 'Experimental restore requires reconciliation';
}

/// Caller must retain the incomplete destination if cleanup/release fails.
final class ExperimentalRestoreCleanupRequired implements Exception {
  ExperimentalRestoreCleanupRequired(
    this.fixtureId,
    this.cause,
    this.cleanupError,
  );
  final String fixtureId;
  final Object cause, cleanupError;
  @override
  String toString() => 'Experimental restore cleanup required';
}

/// Transport container for encrypted head + encrypted catalog. No plaintext.
/// Outer inventory authenticates this container; head authenticates raw catalog.
final class ExperimentalRestoreCatalogBundle {
  ExperimentalRestoreCatalogBundle._();
  static const _magic = [0x44, 0x53, 0x43, 0x42, 1];
  static const maxBytes =
      5 +
      ExperimentalWalletCatalogSession.headBytes +
      ExperimentalWalletCatalogSession.maxPlaintextBytes +
      93;
  static const maxRetainedBytes =
      7 +
      ExperimentalRetainedCut.maxSnapshots *
          (ExperimentalWalletCatalogSession.headBytes +
              4 +
              ExperimentalWalletCatalogSession.maxPlaintextBytes +
              93);

  /// Version2 carries an exact ordered chain; version1 readers must refuse it.
  static Uint8List encodeRetained(
    List<ExperimentalRetainedSnapshot> snapshots,
  ) {
    if (snapshots.isEmpty ||
        snapshots.length > ExperimentalRetainedCut.maxSnapshots)
      throw const FormatException('Retained bundle count');
    final output = BytesBuilder();
    final prefix = Uint8List.fromList([0x44, 0x53, 0x43, 0x42, 2, 0, 0]);
    ByteData.sublistView(prefix).setUint16(5, snapshots.length, Endian.big);
    output.add(prefix);
    for (final snapshot in snapshots) {
      final catalog = snapshot.catalog;
      final length = Uint8List(4);
      ByteData.sublistView(length).setUint32(0, catalog.length, Endian.big);
      output.add(snapshot.head);
      output.add(length);
      output.add(catalog);
    }
    return output.takeBytes();
  }

  static List<ExperimentalRetainedSnapshot> decodeSnapshots(Uint8List bytes) {
    if (bytes.length < 5 || bytes.length > maxRetainedBytes)
      throw const FormatException('Retained bundle bounds');
    if (bytes[4] == 1) {
      final legacy = decode(bytes);
      return [
        ExperimentalRetainedSnapshot(
          head: legacy.head,
          catalog: legacy.catalog,
        ),
      ];
    }
    if (bytes.length < 7 || bytes[4] != 2)
      throw const FormatException('Retained bundle version');
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != _magic[i])
        throw const FormatException('Retained bundle magic');
    }
    final view = ByteData.sublistView(bytes),
        count = view.getUint16(5, Endian.big);
    if (count < 1 || count > ExperimentalRetainedCut.maxSnapshots)
      throw const FormatException('Retained bundle count');
    var offset = 7;
    final records = <ExperimentalRetainedSnapshot>[];
    for (var i = 0; i < count; i++) {
      const prefix = ExperimentalWalletCatalogSession.headBytes + 4;
      if (bytes.length - offset < prefix)
        throw const FormatException('Truncated retained record');
      final head = Uint8List.sublistView(
        bytes,
        offset,
        offset + ExperimentalWalletCatalogSession.headBytes,
      );
      final length = view.getUint32(
        offset + ExperimentalWalletCatalogSession.headBytes,
        Endian.big,
      );
      offset += prefix;
      if (length < 95 ||
          length > ExperimentalWalletCatalogSession.maxPlaintextBytes + 93 ||
          length > bytes.length - offset)
        throw const FormatException('Retained record length');
      records.add(
        ExperimentalRetainedSnapshot(
          head: head,
          catalog: Uint8List.sublistView(bytes, offset, offset + length),
        ),
      );
      offset += length;
    }
    if (offset != bytes.length)
      throw const FormatException('Trailing retained records');
    return List.unmodifiable(records);
  }

  static Uint8List encode(Uint8List head, Uint8List catalog) {
    if (head.length != ExperimentalWalletCatalogSession.headBytes ||
        catalog.isEmpty ||
        catalog.length >
            ExperimentalWalletCatalogSession.maxPlaintextBytes + 93) {
      throw const FormatException('Catalog bundle bounds');
    }
    return Uint8List.fromList([..._magic, ...head, ...catalog]);
  }

  static ({Uint8List head, Uint8List catalog}) decode(Uint8List bytes) {
    const offset = 5 + ExperimentalWalletCatalogSession.headBytes;
    if (bytes.length <= offset || bytes.length > maxBytes)
      throw const FormatException('Catalog bundle bounds');
    for (var i = 0; i < 5; i++) {
      if (bytes[i] != _magic[i])
        throw const FormatException('Unsupported catalog bundle');
    }
    return (
      head: Uint8List.fromList(bytes.sublist(5, offset)),
      catalog: Uint8List.fromList(bytes.sublist(offset)),
    );
  }
}

final class _Discard implements ExperimentalPlaintextQuarantine {
  @override
  Future<void> append(Uint8List chunk) async {}
  @override
  Future<void> discard() async {}
}

/// Destination MUST be newly created, app-private, immutable and owned by this
/// restore. Port callbacks are trusted adapter contracts, not security proofs.
/// Recovery key is borrowed; temporary root/derived keys are always disposed.
Future<String> restoreExperimentalCatalogArchive({
  required SodiumSumo sodium,
  required SecureKey recoveryKey,
  required Uint8List expectedVaultId,
  required Uint8List expectedSnapshotId,
  required Uint8List expectedEnvelopeId,
  required Stream<Uint8List> archive,

  /// Called once after envelope unwrap, before async destination work. The
  /// caller may dispose its borrowed recovery key here; this is NOT proof of a
  /// complete/authenticated archive or permission to publish restored state.
  void Function()? onRecoveryKeyConsumed,
  Future<ExperimentalSyntheticCiphertextStore> Function()? createIsolated,
  Future<ExperimentalSyntheticCiphertextStore> Function(
    SecureKey root,
    Uint8List vault,
  )?
  createFromRecoveredRoot,
  Future<void> Function()? publishRestoredEnrollment,
  Future<void> Function(Uint8List verifiedHead)?
  publishRestoredEnrollmentWithHead,
  void Function(void Function()? revoke)? registerKeyRevocation,
  bool requireRetainedHistory = false,
  required Future<void> Function(String fixture) cleanupIncomplete,
  required void Function() checkActive,
}) async {
  if ((createIsolated == null) == (createFromRecoveredRoot == null))
    throw ArgumentError('Exactly one isolated destination factory is required');
  if (publishRestoredEnrollment != null &&
      publishRestoredEnrollmentWithHead != null)
    throw ArgumentError('One enrollment publication callback required');
  // Snapshot caller-owned identities before asynchronous parsing.
  Uint8List identity(Uint8List bytes) {
    if (bytes.length != 16 || bytes.every((b) => b == 0))
      throw ArgumentError('Invalid restore identity');
    return Uint8List.fromList(bytes);
  }

  final vault = identity(expectedVaultId),
      snapshot = identity(expectedSnapshotId),
      envelopeId = identity(expectedEnvelopeId);
  if (recoveryKey.length != 32) throw ArgumentError('Recovery key bounds');
  SecureKey? root, inventoryKey;
  ExperimentalWalletCatalogSession? keys;
  ExperimentalBackupInventory? inventory;
  ExperimentalSyntheticCiphertextStore? store;
  final inventorySession = ExperimentalInventorySession();
  Uint8List? encodedHead, catalogId, selectedEnvelope;
  List<ExperimentalRetainedSnapshot>? retainedSnapshots;
  void Function()? revokeHistory;
  var active = true, publicationAttempted = false, eligibleForCleanup = false;
  void revoke() {
    active = false;
    revokeHistory?.call();
    keys?.close();
    inventorySession.invalidate();
    root?.dispose();
    inventoryKey?.dispose();
  }

  void check() {
    checkActive();
    if (!active) throw StateError('Restore revoked');
    keys?.checkActive();
  }

  Future<Uint8List> bounded(Stream<Uint8List> stream, int maximum) async {
    final result = BytesBuilder();
    await for (final bytes in stream) {
      check();
      if (bytes.isEmpty ||
          bytes.length > 65536 ||
          result.length + bytes.length > maximum) {
        throw const FormatException('Restore metadata bounds');
      }
      result.add(bytes);
    }
    check();
    return result.takeBytes();
  }

  try {
    registerKeyRevocation?.call(revoke);
    check();
    await ExperimentalBackupArchive.read(
      archive: archive,
      checkActive: check,
      bootstrap: (bootstrap) async {
        check();
        if (!sodium.memcmp(vault, bootstrap.vaultId) ||
            !sodium.memcmp(snapshot, bootstrap.snapshotId) ||
            !sodium.memcmp(envelopeId, bootstrap.envelopeId))
          throw const FormatException('Restore identity mismatch');
        root = ExperimentalRecoveryEnvelope.unwrap(
          sodium: sodium,
          recoveryKey: recoveryKey,
          expectedVaultId: vault,
          expectedEnvelopeId: envelopeId,
          encoded: bootstrap.envelope,
        );
        onRecoveryKeyConsumed?.call();
        check();
        final outerEnvelope = Uint8List.fromList(bootstrap.envelope);
        inventoryKey = sodium.crypto.kdf.deriveFromKey(
          masterKey: root!,
          context: 'DSINV001',
          subkeyId: BigInt.one,
          subkeyLen: 32,
        );
        inventory = ExperimentalBackupInventory.open(
          sodium: sodium,
          inventoryKey: inventoryKey!,
          expectedVaultId: vault,
          expectedSnapshotId: snapshot,
          expectedEnvelopeId: envelopeId,
          encoded: bootstrap.inventory,
          session: inventorySession,
        );
        await inventory!.verifyObject(
          id: envelopeId,
          ciphertext: Stream.value(outerEnvelope),
        );
        selectedEnvelope = outerEnvelope;
        keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root!,
          vaultId: vault,
        );
        inventoryKey!.dispose();
        inventoryKey = null;
        check();
        store = createFromRecoveredRoot == null
            ? await createIsolated!()
            : await createFromRecoveredRoot(root!, Uint8List.fromList(vault));
        store!.onRevoked = revoke;
        check();
        if (await store!.readHead() != null)
          throw StateError('Restore destination is not empty');
        eligibleForCleanup = true;
        check();
        return (entry, stream) async {
          check();
          inventory!.requireMatchingEntry(entry);
          if (entry.kind == 2) {
            if (encodedHead != null)
              throw const FormatException('Multiple catalog bundles');
            final bytes = await bounded(
              stream,
              ExperimentalRestoreCatalogBundle.maxRetainedBytes,
            );
            // Inventory verifies exact transported container bytes.
            Stream<Uint8List> parts() async* {
              for (var i = 0; i < bytes.length; i += 65536) {
                yield Uint8List.fromList(
                  bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
                );
              }
            }

            await inventory!.verifyObject(id: entry.id, ciphertext: parts());
            final snapshots = ExperimentalRestoreCatalogBundle.decodeSnapshots(
              bytes,
            );
            if (requireRetainedHistory && bytes[4] != 2)
              throw const FormatException(
                'Complete retained history is required',
              );
            final bundle = snapshots.first;
            if (bytes[4] == 2) retainedSnapshots = snapshots;
            final head = keys!.openHead(bundle.head);
            if (!sodium.memcmp(head.snapshotId, snapshot) ||
                !sodium.memcmp(head.catalogId, entry.id)) {
              throw const FormatException('Archive/catalog context mismatch');
            }
            keys!.openCatalog(
              head,
              bundle.catalog,
            ); // Authenticate before installation.
            encodedHead = bundle.head;
            catalogId = head.catalogId;
            final seen = <String>{};
            for (final snapshot in snapshots) {
              check();
              final selected = keys!.openHead(snapshot.head);
              final id = selected.catalogId
                  .map((b) => b.toRadixString(16).padLeft(2, '0'))
                  .join();
              if (!seen.add(id))
                throw const FormatException('Duplicate retained catalog');
              await store!.installObject(
                selected.catalogId,
                Stream.value(snapshot.catalog),
              );
            }
          } else {
            // Transport authenticates the inventory entry. Installed bytes are
            // subsequently hashed and AEAD-verified from the immutable store.
            await store!.installObject(entry.id, stream);
          }
          check();
        };
      },
    );
    // read() has now accepted the completion marker AND EOF. Nothing published.
    check();
    if (encodedHead == null ||
        catalogId == null ||
        store == null ||
        inventory == null ||
        keys == null) {
      throw const FormatException('Incomplete restore');
    }
    final installedCatalog = await bounded(
      store!.readObject(catalogId!),
      ExperimentalWalletCatalogSession.maxPlaintextBytes + 93,
    );
    final opened = keys!.openCatalog(
      keys!.openHead(encodedHead!),
      installedCatalog,
    );
    final retained = retainedSnapshots;
    ExperimentalRetainedCut? retainedCut;
    if (retained != null) {
      final cut = await verifyExperimentalRetainedHistory(
        sodium: sodium,
        rootKey: root!,
        vaultId: vault,
        head: encodedHead!,
        readObject: store!.readObject,
        checkActive: check,
        registerKeyRevocation: (callback) => revokeHistory = callback,
      );
      retainedCut = cut;
      check();
      if (cut.snapshots.length != retained.length)
        throw const FormatException('Retained history closure');
      for (var i = 0; i < retained.length; i++) {
        if (!sodium.memcmp(cut.snapshots[i].head, retained[i].head))
          throw const FormatException('Retained history order');
      }
      inventory!.requireExactPayloadEntries(cut.payloads);
    } else
      inventory!.requireExactPayloadEntries([
        for (final doc in keys!.documents(opened))
          for (final asset in doc.assets)
            ExperimentalBackupEntry(
              id: asset.payloadId,
              kind: 3,
              length: asset.ciphertextBytes,
              digest: asset.digest,
            ),
      ]);
    final verified = await keys!.verifyAll(
      opened,
      readCiphertext: store!.readObject,
      createQuarantine: _Discard.new,
    );
    check();
    final head = keys!.headForCommit(verified, encodedHead!);
    final registry = keys!.recovery(opened);
    String hex(Uint8List value) =>
        value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final occupied = <String>{
      hex(catalogId!),
      if (retained != null)
        for (final snapshot in retained)
          hex(keys!.openHead(snapshot.head).catalogId),
      if (retainedCut != null)
        for (final entry in retainedCut.payloads) hex(entry.id)
      else
        for (final doc in keys!.documents(opened))
          for (final asset in doc.assets) hex(asset.payloadId),
    };
    if (selectedEnvelope == null || occupied.contains(hex(envelopeId))) {
      throw const FormatException(
        'Selected recovery restore identity collision',
      );
    }
    var selectedIsRegistered = false;
    if (registry != null) {
      for (final entry in registry.entries) {
        if (occupied.contains(hex(entry.envelopeId)))
          throw const FormatException('Recovery restore identity collision');
        if (sodium.memcmp(entry.envelopeId, envelopeId)) {
          if (!sodium.memcmp(entry.recoveryEnvelope, selectedEnvelope!))
            throw const FormatException(
              'Selected recovery registration mismatch',
            );
          selectedIsRegistered = true;
        }
      }
      for (final entry in registry.entries) {
        await materializeExperimentalRecoveryEnvelope(
          sodium: sodium,
          store: store!,
          registration: entry,
          checkActive: check,
        );
        check();
      }
    }
    if (!selectedIsRegistered) {
      await materializeExperimentalSelectedRecoveryEnvelope(
        sodium: sodium,
        store: store!,
        vaultId: vault,
        envelopeId: envelopeId,
        recoveryEnvelope: selectedEnvelope!,
        checkActive: check,
      );
      check();
    }
    publicationAttempted = true;
    await store!.commitHead(null, head);
    check();
    final actualHead = await store!.readHead();
    check();
    if (actualHead == null || !sodium.memcmp(actualHead, head))
      throw StateError('Restored head needs reconciliation');
    await store!.close();
    check();
    if (publishRestoredEnrollmentWithHead != null) {
      await publishRestoredEnrollmentWithHead(Uint8List.fromList(head));
    } else {
      await publishRestoredEnrollment?.call();
    }
    check();
    return store!.fixtureId;
  } catch (error) {
    final destination = store;
    if (destination != null) {
      if (publicationAttempted) {
        try {
          await destination.close();
        } catch (_) {
          /* Retain destination. */
        }
        throw ExperimentalRestoreNeedsReconciliation(
          destination.fixtureId,
          error,
        );
      }
      if (!eligibleForCleanup) {
        try {
          await destination.close();
        } catch (_) {
          /* Preserve uncertain ownership. */
        }
        throw ExperimentalRestoreCleanupRequired(
          destination.fixtureId,
          error,
          StateError('Destination isolation not established; retained'),
        );
      }
      try {
        await destination.close();
        await cleanupIncomplete(destination.fixtureId);
      } catch (cleanup) {
        throw ExperimentalRestoreCleanupRequired(
          destination.fixtureId,
          error,
          cleanup,
        );
      }
    }
    rethrow;
  } finally {
    try {
      registerKeyRevocation?.call(null);
    } finally {
      revoke();
    }
  }
}
