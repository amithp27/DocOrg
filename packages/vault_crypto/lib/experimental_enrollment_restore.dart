/// New-device enrollment over fully verified retained archive recovery.
/// Trusted fresh-destination port only; native hardware/sink admission separate.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_device_enrollment.dart';
import 'experimental_enrollment_publication.dart';
import 'experimental_isolated_restore.dart';
import 'experimental_paged_backup.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_synthetic_enrollment_probe.dart';

/// Caller must provide a NEW enrollment-creation port, never the existing wallet
/// port. Native ownership must reserve exclusively before generating its key;
/// create:true must refuse existing state. The kit/archive are never modified.
/// Failed/ambiguous new destinations remain for explicit repair, never erased.
Future<String> restoreExperimentalDeviceEnrollment({
  required SodiumSumo sodium,
  required ExperimentalEnrollmentRootPort port,
  required SecureKey recoveryKey,
  required Uint8List expectedVaultId,
  required Uint8List? expectedSnapshotId,
  int archiveVersion = 1,
  required Uint8List expectedEnvelopeId,
  required Stream<Uint8List> archive,
  void Function()? onRecoveryKeyConsumed,

  /// Native wrap may reserve durable state before returning a locator. A failed
  /// call after this point must not imply that no destination exists.
  void Function()? onEnrollmentCreationAttempted,
  ExperimentalBeforeEnrollmentPublication? beforeEnrollmentPublication,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) async {
  if ((archiveVersion != 1 && archiveVersion != 2) ||
      (archiveVersion == 1 && expectedSnapshotId == null) ||
      (archiveVersion == 2 && expectedSnapshotId != null))
    throw ArgumentError('Restore archive version context');
  var active = true;
  void Function()? child;
  Future<void>? cancelling;
  Object? cancelError, primary;
  Uint8List? record;
  Uint8List? pendingTransfer;
  String? locator;
  void check() {
    if (!active) throw StateError('Enrollment restore revoked');
  }

  void revoke() {
    active = false;
    try {
      beforeEnrollmentPublication?.revoke();
    } catch (error) {
      cancelError ??= error;
    }
    pendingTransfer?.fillRange(0, pendingTransfer!.length, 0);
    try {
      child?.call();
      child = null;
    } finally {
      cancelling ??= () async {
        try {
          await beforeEnrollmentPublication?.close();
          await port.cancel();
        } catch (error) {
          cancelError = error;
        }
      }();
    }
  }

  Future<ExperimentalSyntheticCiphertextStore> create(
    SecureKey root,
    Uint8List vault,
  ) async {
    check();
    final transfer = root.runUnlockedSync(Uint8List.fromList);
    pendingTransfer = transfer;
    late Uint8List wrapper;
    try {
      onEnrollmentCreationAttempted?.call();
      check();
      wrapper = await port.wrap(transfer, vault);
    } finally {
      transfer.fillRange(0, transfer.length, 0);
      if (identical(pendingTransfer, transfer)) pendingTransfer = null;
    }
    check();
    locator = port.enrollmentId;
    final store = port.storeId;
    if (locator == null ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(locator!) ||
        store == null ||
        store.length != 16 ||
        wrapper.length != 100)
      throw const FormatException('Incomplete restored enrollment reservation');
    final enrollment = Uint8List.fromList([
      for (var n = 0; n < 32; n += 2)
        int.parse(locator!.substring(n, n + 2), radix: 16),
    ]);
    final key = Uint8List.fromList(wrapper.sublist(24, 40));
    record = ExperimentalDeviceEnrollment.seal(
      sodium: sodium,
      rootKey: root,
      vaultId: vault,
      enrollmentId: enrollment,
      keyId: key,
      storeId: store,
      wrappedRoot: wrapper,
      createdAtUtc: DateTime.now().toUtc(),
    );
    ExperimentalDeviceEnrollment.open(
      sodium: sodium,
      rootKey: root,
      encoded: record!,
      expectedVaultId: vault,
      expectedEnrollmentId: enrollment,
      expectedKeyId: key,
      expectedStoreId: store,
    );
    check();
    return port.openStore(create: true);
  }

  Future<void> publish(Uint8List verifiedHead) async {
    check();
    final candidate = record;
    if (candidate == null) throw StateError('Missing restored enrollment');
    final hook = beforeEnrollmentPublication;
    if (hook != null) {
      await hook.beforePublication(
        Uint8List.fromList(candidate),
        Uint8List.fromList(verifiedHead),
      );
      check();
      await hook.close();
      check();
    }
    await port.publishEnrollment(candidate);
    check();
  }

  try {
    registerKeyRevocation(revoke);
    check();
    if (archiveVersion == 1) {
      await restoreExperimentalCatalogArchive(
        sodium: sodium,
        recoveryKey: recoveryKey,
        expectedVaultId: expectedVaultId,
        expectedSnapshotId: expectedSnapshotId!,
        expectedEnvelopeId: expectedEnvelopeId,
        archive: archive,
        onRecoveryKeyConsumed: onRecoveryKeyConsumed,
        requireRetainedHistory: true,
        registerKeyRevocation: (callback) => child = callback,
        checkActive: check,
        createFromRecoveredRoot: create,
        publishRestoredEnrollmentWithHead: publish,
        cleanupIncomplete: (_) async {
          // No generic recursive deletion or enrolled-key orphan repair. The new
          // native ownership journal must be reconciled by its exact owner.
          throw StateError(
            'Incomplete enrolled destination retained for repair',
          );
        },
      );
    } else {
      final restored = await restoreExperimentalPagedBackup(
        sodium: sodium,
        recoveryKey: recoveryKey,
        expectedVaultId: expectedVaultId,
        expectedEnvelopeId: expectedEnvelopeId,
        archive: archive,
        onRecoveryKeyConsumed: onRecoveryKeyConsumed,
        createIsolated: create,
        checkActive: check,
        registerKeyRevocation: (callback) => child = callback,
      );
      try {
        check();
        await publish(restored.head);
        check();
      } catch (error) {
        throw ExperimentalRestoreNeedsReconciliation(
          locator ?? restored.fixtureId,
          error,
        );
      }
    }
    check();
    return locator!;
  } catch (error) {
    primary = error;
    rethrow;
  } finally {
    Object? cleanupFailure;
    try {
      revoke();
    } catch (error) {
      cleanupFailure = error;
    }
    // Revocation failure must not bypass the native cancellation/close barrier.
    try {
      await cancelling;
      if (cancelError != null) throw cancelError!;
    } catch (error) {
      cleanupFailure ??= error;
    }
    try {
      await beforeEnrollmentPublication?.close();
      await port.close();
    } catch (error) {
      cleanupFailure ??= error;
    }
    if (cleanupFailure == null) {
      registerKeyRevocation(null);
    } else {
      // Preserve the exact asynchronous store/key retry owner as well as the
      // registered synchronous key revoker. Never hide it inside a plain cause.
      if (primary is ExperimentalPagedBackupCleanupRequired) throw primary;
      if (cleanupFailure is ExperimentalPagedBackupCleanupRequired)
        throw cleanupFailure;
      throw ExperimentalRestoreNeedsReconciliation(locator ?? 'unpublished', (
        operation: primary,
        cleanup: cleanupFailure,
      ));
    }
  }
}
