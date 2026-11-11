/// New-device enrollment over fully verified retained archive recovery.
/// Trusted fresh-destination port only; native hardware/sink admission separate.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_device_enrollment.dart';
import 'experimental_isolated_restore.dart';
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
  required Uint8List expectedSnapshotId,
  required Uint8List expectedEnvelopeId,
  required Stream<Uint8List> archive,
  void Function()? onRecoveryKeyConsumed,

  /// Native wrap may reserve durable state before returning a locator. A failed
  /// call after this point must not imply that no destination exists.
  void Function()? onEnrollmentCreationAttempted,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) async {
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
    pendingTransfer?.fillRange(0, pendingTransfer!.length, 0);
    try {
      child?.call();
    } finally {
      cancelling ??= () async {
        try {
          await port.cancel();
        } catch (error) {
          cancelError = error;
        }
      }();
    }
  }

  try {
    registerKeyRevocation(revoke);
    check();
    await restoreExperimentalCatalogArchive(
      sodium: sodium,
      recoveryKey: recoveryKey,
      expectedVaultId: expectedVaultId,
      expectedSnapshotId: expectedSnapshotId,
      expectedEnvelopeId: expectedEnvelopeId,
      archive: archive,
      onRecoveryKeyConsumed: onRecoveryKeyConsumed,
      requireRetainedHistory: true,
      registerKeyRevocation: (callback) => child = callback,
      checkActive: check,
      createFromRecoveredRoot: (root, vault) async {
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
          throw const FormatException(
            'Incomplete restored enrollment reservation',
          );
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
      },
      publishRestoredEnrollment: () async {
        check();
        final candidate = record;
        if (candidate == null) throw StateError('Missing restored enrollment');
        await port.publishEnrollment(candidate);
        check();
      },
      cleanupIncomplete: (_) async {
        // No generic recursive deletion or enrolled-key orphan repair. The new
        // native ownership journal must be reconciled by its exact owner.
        throw StateError('Incomplete enrolled destination retained for repair');
      },
    );
    check();
    return locator!;
  } catch (error) {
    primary = error;
    rethrow;
  } finally {
    try {
      registerKeyRevocation(null);
    } finally {
      revoke();
      try {
        await cancelling;
        await port.close();
        if (cancelError != null) throw cancelError!;
      } catch (cleanup) {
        throw ExperimentalRestoreNeedsReconciliation(locator ?? 'unpublished', (
          operation: primary,
          cleanup: cleanup,
        ));
      }
    }
  }
}
