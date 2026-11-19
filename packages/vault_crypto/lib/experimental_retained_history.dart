/// Bounded authenticated ancestry walk, not rollback freshness or GC authority.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_backup_inventory.dart';
import 'experimental_backup_archive.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_recovery_registry.dart';

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class ExperimentalLegacyHistoryUnavailable implements Exception {
  @override
  String toString() =>
      'Retained history is not established; original wallet preserved';
}

final class ExperimentalRetainedSnapshot {
  ExperimentalRetainedSnapshot({
    required Uint8List head,
    required Uint8List catalog,
  }) : _head = Uint8List.fromList(head),
       _catalog = Uint8List.fromList(catalog) {
    if (head.length != ExperimentalWalletCatalogSession.headBytes ||
        catalog.length < 95 ||
        catalog.length >
            ExperimentalWalletCatalogSession.maxPlaintextBytes + 93)
      throw const FormatException('Retained snapshot bounds');
  }
  final Uint8List _head, _catalog;
  Uint8List get head => Uint8List.fromList(_head);
  Uint8List get catalog => Uint8List.fromList(_catalog);
}

final class ExperimentalRetainedCut {
  ExperimentalRetainedCut._(this.snapshots, this.payloads);
  static const maxSnapshots = 128;

  /// Current revision first, followed by its exact authenticated parents.
  final List<ExperimentalRetainedSnapshot> snapshots;
  final List<ExperimentalBackupEntry> payloads;
}

/// Reads every ancestor and verifies every referenced payload under its own
/// catalog context/key, including files only present in logically deleted history.
/// The caller supplies a pinned, immutable, exclusive read lease. No object is
/// changed/deleted; missing/legacy/cyclic/over-budget history blocks completion.
Future<ExperimentalRetainedCut> verifyExperimentalRetainedHistory({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required Uint8List head,
  required Stream<Uint8List> Function(Uint8List id) readObject,
  required void Function() checkActive,
  required void Function(void Function()? revoke) registerKeyRevocation,
  void Function(Future<void> Function() close, bool retain)?
  registerVerificationCleanup,
}) async {
  if (head.length != ExperimentalWalletCatalogSession.headBytes)
    throw ArgumentError('History head bounds');
  final vault = Uint8List.fromList(vaultId);
  Uint8List? cursor = Uint8List.fromList(head);
  final snapshots = <ExperimentalRetainedSnapshot>[],
      payloads = <String, ExperimentalBackupEntry>{};
  final seenCatalogs = <String>{}, seenSnapshots = <String>{};
  final recoveryIds = <String>{};
  Map<String, ExperimentalRecoveryRegistration>? childRecovery;
  var aggregate = 0;
  ExperimentalWalletCatalogSession? keys;
  ExperimentalRetainedPayloadVerifier? payloadVerifier;
  ExperimentalCatalogOpeningCleanupRequired? openingCleanup;
  var active = true;
  void revoke() {
    active = false;
    Object? failure;
    StackTrace? trace;
    for (final close in <void Function()>[
      () => openingCleanup?.retryClose(),
      () => keys?.close(),
      () => payloadVerifier?.close(),
    ]) {
      try {
        close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  void check() {
    checkActive();
    if (!active) throw StateError('History verification revoked');
    keys?.checkActive();
  }

  try {
    registerKeyRevocation(revoke);
    check();
    payloadVerifier = ExperimentalRetainedPayloadVerifier(
      sodium: sodium,
      vaultId: vault,
      readCiphertext: readObject,
      checkActive: check,
      registerVerificationCleanup: registerVerificationCleanup,
    );
    while (cursor != null) {
      check();
      if (snapshots.length >= ExperimentalRetainedCut.maxSnapshots)
        throw const FormatException('Retained snapshot limit');
      keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vault,
      );
      final openedHead = keys.openHead(cursor);
      if (recoveryIds.contains(_hex(openedHead.catalogId)) ||
          payloads.containsKey(_hex(openedHead.catalogId)) ||
          !seenCatalogs.add(_hex(openedHead.catalogId)) ||
          !seenSnapshots.add(_hex(openedHead.snapshotId)))
        throw const FormatException('Repeated retained revision');
      final bytes = BytesBuilder();
      await for (final part in readObject(openedHead.catalogId)) {
        check();
        if (part.isEmpty ||
            part.length > 65536 ||
            bytes.length + part.length >
                ExperimentalWalletCatalogSession.maxPlaintextBytes + 93)
          throw const FormatException('Retained catalog bounds');
        bytes.add(part);
      }
      check();
      final encoded = bytes.takeBytes();
      final opened = keys.openCatalog(openedHead, encoded);
      if (!keys.tracksHistory(opened))
        throw ExperimentalLegacyHistoryUnavailable();
      final registrations =
          keys.recovery(opened)?.entries ??
          const <ExperimentalRecoveryRegistration>[];
      final child = childRecovery;
      if (child != null) {
        for (final entry in registrations) {
          final newer = child[_hex(entry.envelopeId)];
          final oldHeader = entry.passwordBackupHeader,
              newHeader = newer?.passwordBackupHeader;
          final sameHeader = oldHeader == null
              ? newHeader == null
              : newHeader != null &&
                    oldHeader.length == newHeader.length &&
                    sodium.memcmp(oldHeader, newHeader);
          if (newer == null ||
              !sameHeader ||
              newer.createdAtUtc != entry.createdAtUtc ||
              !sodium.memcmp(newer.recoveryEnvelope, entry.recoveryEnvelope) ||
              !sodium.memcmp(newer.digest, entry.digest)) {
            throw const FormatException(
              'Retained recovery registration changed or missing',
            );
          }
        }
      }
      childRecovery = {
        for (final entry in registrations) _hex(entry.envelopeId): entry,
      };
      for (final entry in registrations) {
        final identity = _hex(entry.envelopeId);
        if (seenCatalogs.contains(identity) || payloads.containsKey(identity)) {
          throw const FormatException('Recovery/history identity collision');
        }
        recoveryIds.add(identity);
      }
      for (final doc in keys.documents(opened)) {
        for (final asset in doc.assets) {
          final id = _hex(asset.payloadId), existing = payloads[id];
          if (seenCatalogs.contains(id) || recoveryIds.contains(id))
            throw const FormatException('Payload/catalog identity collision');
          final entry = ExperimentalBackupEntry(
            id: asset.payloadId,
            kind: 3,
            length: asset.ciphertextBytes,
            digest: asset.digest,
          );
          if (existing != null &&
              (existing.length != entry.length ||
                  !sodium.memcmp(existing.digest, entry.digest)))
            throw const FormatException('Conflicting retained payload');
          if (existing == null) {
            aggregate += entry.length;
            if (aggregate > ExperimentalBackupArchive.maxAggregateBytes)
              throw const FormatException('Retained aggregate limit');
          }
          payloads[id] = entry;
          if (payloads.length > ExperimentalBackupInventory.maxEntries - 2)
            throw const FormatException('Retained payload limit');
        }
      }
      await payloadVerifier.verifyCatalog(keys, opened);
      check();
      snapshots.add(
        ExperimentalRetainedSnapshot(head: cursor, catalog: encoded),
      );
      cursor = keys.parentHead(opened);
      keys.close();
      keys = null;
    }
    check();
    return ExperimentalRetainedCut._(
      List.unmodifiable(snapshots),
      List.unmodifiable(payloads.values),
    );
  } on ExperimentalCatalogOpeningCleanupRequired catch (error) {
    openingCleanup = error;
    rethrow;
  } finally {
    var released = false;
    try {
      revoke();
      released = true;
    } finally {
      if (released) registerKeyRevocation(null);
    }
  }
}
