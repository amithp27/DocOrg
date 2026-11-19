/// Account-independent, owned restore into a NEW enrollment. Generated only.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_enrollment_publication.dart';
import 'experimental_enrollment_restore.dart';
import 'experimental_paged_backup.dart';
import 'experimental_isolated_restore.dart';
import 'experimental_recovery_check.dart';
import 'experimental_recovery_kit.dart';
import 'experimental_password_backup_header.dart';
import 'experimental_restore_archive_input.dart';
import 'experimental_synthetic_enrollment_probe.dart';
import 'experimental_retained_history.dart';

enum ExperimentalUserRestorePhase {
  idle,
  choosingKey,
  choosingArchive,
  readingKey,
  readingArchive,
  restoring,
  complete,
  cancelled,
  failed,
  reconciliationRequired,
  cleanupRequired,
}

final class ExperimentalUserRestoreFailure implements Exception {
  ExperimentalUserRestoreFailure({
    required this.newEnrollmentMayExist,
    required this.cleanupRequired,
    required this.enrollmentId,
    this.sourceNeedsUpgrade = false,
  });
  final bool newEnrollmentMayExist, cleanupRequired, sourceNeedsUpgrade;
  final String? enrollmentId;
  @override
  String toString() => cleanupRequired
      ? 'Restore cleanup must finish before replacement'
      : newEnrollmentMayExist
      ? 'Restored destination needs reconciliation'
      : sourceNeedsUpgrade
      ? 'Wallet storage needs an update; original files kept'
      : 'Restore did not finish; original files have been kept';
}

/// Legacy selection locks first. Password flows can defer that lock until the
/// selected recovery material and archive identity have been checked. Fresh
/// enrollment always starts after the old wallet lock completes. The
/// selected plaintext recovery key is intentionally portable: reading it must
/// NOT require the old device key or an account. A trusted native fresh-port
/// adapter must require real OS authentication when wrapping the recovered root.
/// Public archive hints cannot authorize publication. No original is replaced,
/// erased or automatically adopted as the current wallet.
final class ExperimentalUserRestore {
  ExperimentalUserRestore({
    required this.lockExistingWallet,
    required this.chooseKey,
    required this.chooseArchive,
    required this.cancelKeySelection,
    required this.cancelArchiveSelection,
    required this.waitForForeground,
    required this.isCurrent,
    required this.createFreshPort,
    this.prepareArchive,
    this.archiveSelectionIsExternal = true,
    this.archiveFirst = false,
    this.lockAfterSelection = false,
    this.onChanged,
    this.createPublicationHook,
  });
  final Future<void> Function() lockExistingWallet,
      cancelKeySelection,
      cancelArchiveSelection,
      waitForForeground;

  /// Keep cancellation/incorrect password nonintrusive; never defer past new custody.
  final bool lockAfterSelection;
  final Future<ExperimentalKitSource?> Function() chooseKey;
  final Future<ExperimentalRestoreArchiveSource?> Function() chooseArchive;

  /// Synchronous, side-effect-free construction; no native IO before return.
  /// Returned port must reserve a NEW enrollment on wrap and refuse overwrite.
  final ExperimentalEnrollmentRootPort Function() createFreshPort;
  final ExperimentalBeforeEnrollmentPublication Function(
    ExperimentalEnrollmentRootPort,
  )?
  createPublicationHook;
  ExperimentalBeforeEnrollmentPublication? _publicationHook;

  /// Local source acquisition has no system picker lifecycle grace.
  final bool archiveSelectionIsExternal;
  final bool archiveFirst;

  /// Optional synchronous setup for an already OWNED local repair input. No
  /// native IO/chooser here; it must own any copied key and join cleanup. The
  /// borrowed key remains valid only until the restore engine consumes it.
  final void Function(
    ExperimentalRestoreArchiveSource selected,
    SodiumSumo sodium,
    SecureKey recoveryKey,
    Uint8List vaultId,
    Uint8List envelopeId,
  )?
  prepareArchive;

  /// Action/lifecycle freshness, never an assertion of OS authentication.
  final bool Function() isCurrent;
  final void Function()? onChanged;
  ExperimentalKitSource? _key;
  ExperimentalRestoreArchiveInput? _archive;
  ExperimentalEnrollmentRootPort? _port;
  ExperimentalRecoveryKitMaterial? _material;
  SecureKey? _secret;
  Uint8List? _bytes;
  void Function()? _child;
  Object? _wipeFailure, _childFailure;
  final _pagedCleanup = <ExperimentalPagedBackupCleanupRequired>{};
  final _revoked = Completer<void>();
  Future<String?>? _running;
  Future<String>? _restoring;
  Future<void>? _interrupting, _cancelling;
  String? _locator;
  bool _busy = false,
      _cancelled = false,
      _disposed = false,
      _uncertain = false,
      _destinationAttempted = false;
  bool _sourceNeedsUpgrade = false;
  bool get sourceNeedsUpgrade => _sourceNeedsUpgrade;
  ExperimentalUserRestorePhase _phase = ExperimentalUserRestorePhase.idle;
  ExperimentalUserRestorePhase get phase => _phase;
  bool get isBusy => _busy;
  String? get recoveredEnrollmentId => _locator;
  bool get awaitingExternalSelection =>
      _busy &&
      !_cancelled &&
      (_phase == ExperimentalUserRestorePhase.choosingKey ||
          archiveSelectionIsExternal &&
              _phase == ExperimentalUserRestorePhase.choosingArchive);
  void _state(ExperimentalUserRestorePhase phase) {
    _phase = phase;
    try {
      onChanged?.call();
    } catch (_) {
      /* Observers cannot defeat cleanup. */
    }
  }

  void _check() {
    if (_disposed || _cancelled || !isCurrent())
      throw StateError('Restore action revoked');
  }

  void _record(Object error) {
    if (error is ExperimentalPagedBackupCleanupRequired) {
      _pagedCleanup.add(error);
      _uncertain |= error.publicationMayHaveOccurred;
    }
    if (error is ExperimentalPagedRestoreNeedsReconciliation) _uncertain = true;
    if (error is ExperimentalLegacyHistoryUnavailable)
      _sourceNeedsUpgrade = true;
    if (error is ExperimentalRestoreNeedsReconciliation ||
        error is ExperimentalRestoreCleanupRequired)
      _uncertain = true;
    _locator ??= _port?.enrollmentId;
  }

  ExperimentalUserRestoreFailure _failure(bool cleanup) =>
      ExperimentalUserRestoreFailure(
        newEnrollmentMayExist:
            _uncertain || _destinationAttempted || _locator != null,
        cleanupRequired: cleanup,
        enrollmentId: _locator,
        sourceNeedsUpgrade: _sourceNeedsUpgrade,
      );
  void _wipe() {
    Object? failure;
    try {
      _material?.dispose();
      _material = null;
    } catch (error) {
      failure = error;
    }
    try {
      _secret?.dispose();
      _secret = null;
    } catch (error) {
      failure ??= error;
    }
    try {
      _bytes?.fillRange(0, _bytes!.length, 0);
      _bytes = null;
    } catch (error) {
      failure ??= error;
    }
    _wipeFailure = failure;
  }

  void _revoke() {
    _cancelled = true;
    try {
      _publicationHook?.revoke();
    } catch (error) {
      _record(error);
    }
    if (!_revoked.isCompleted) _revoked.complete();
    final child = _child;
    try {
      child?.call();
      _child = null;
      _childFailure = null;
    } catch (error) {
      // Retain the exact revoker if opaque root/key disposal did not finish.
      _childFailure = error;
    }
    _wipe();
  }

  Future<void> _interruptAll() {
    if (_interrupting != null) return _interrupting!;
    final result = Completer<void>();
    _interrupting = result.future;
    () async {
      final errors = <Object>[];
      Future<void> stop(Future<void> Function() task) async {
        try {
          await task();
        } catch (error) {
          errors.add(error);
          _record(error);
        }
      }

      await stop(() => _publicationHook?.close() ?? Future.value());
      if (errors.isNotEmpty) {
        _interrupting = null;
        result.completeError(_failure(true));
        return;
      }
      await Future.wait([
        stop(cancelKeySelection),
        stop(cancelArchiveSelection),
        if (_key != null) stop(_key!.interrupt),
        if (_archive != null) stop(_archive!.close),
        if (_port != null) stop(_port!.cancel),
      ]);
      if (errors.isEmpty)
        result.complete();
      else {
        _interrupting = null;
        result.completeError(_failure(true));
      }
    }();
    return result.future;
  }

  Future<void> _closeKey() async {
    if (_key == null) return;
    await _key!.close();
    _key = null;
  }

  Future<void> _settleRestore() async {
    if (_restoring == null) return;
    try {
      _locator ??= await _restoring!;
    } catch (error) {
      _record(error);
    }
  }

  Future<void> _cleanup({required bool interrupt}) async {
    _wipe();
    if (_childFailure != null) _revoke();
    if (interrupt || _wipeFailure != null || _childFailure != null)
      await _interruptAll();
    await _settleRestore();
    for (final owner in _pagedCleanup.toList()) {
      await owner.retryClose();
      _pagedCleanup.remove(owner);
    }
    await _publicationHook?.close();
    await _closeKey();
    if (_archive != null) {
      await _archive!.close();
      _archive = null;
    }
    if (_port != null) {
      await _port!.close();
      _port = null;
    }
    if (_wipeFailure != null) throw _wipeFailure!;
    if (_childFailure != null) throw _childFailure!;
  }

  Future<String?> start() {
    _check();
    if (_running != null || _busy) throw StateError('Restore already used');
    _busy = true;
    final result = Completer<String?>();
    _running = result.future;
    () async {
      try {
        final value = await _perform();
        _busy = false;
        result.complete(value);
      } catch (error, trace) {
        if (_phase != ExperimentalUserRestorePhase.cleanupRequired)
          _busy = false;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> _foreground() async {
    await Future.any<void>([waitForForeground(), _revoked.future]);
    _check();
  }

  Future<String?> _perform() async {
    var failed = false, skipped = false;
    try {
      if (!lockAfterSelection) await lockExistingWallet();
      _check();
      final sodium = await SodiumSumoInit.init();
      _check();
      ExperimentalRestoreArchiveSource? preselected;
      if (archiveFirst) {
        _state(ExperimentalUserRestorePhase.choosingArchive);
        _check();
        preselected = await chooseArchive();
        if (preselected != null)
          _archive = ExperimentalRestoreArchiveInput(
            source: preselected,
            isCurrent: () => !_cancelled && !_disposed && isCurrent(),
          );
        _check();
        if (preselected == null)
          skipped = true;
        else
          await _foreground();
      }
      if (!skipped) {
        _state(ExperimentalUserRestorePhase.choosingKey);
        _check();
        _key = await chooseKey();
        _check();
        if (_key == null)
          skipped = true;
        else {
          await _foreground();
          if (!archiveFirst)
            _state(ExperimentalUserRestorePhase.choosingArchive);
          _check();
          final selected = archiveFirst ? preselected : await chooseArchive();
          if (!archiveFirst && selected != null)
            _archive = ExperimentalRestoreArchiveInput(
              source: selected,
              isCurrent: () => !_cancelled && !_disposed && isCurrent(),
            );
          _check();
          if (selected == null)
            skipped = true;
          else {
            await _foreground();
            _state(ExperimentalUserRestorePhase.readingKey);
            _check();
            _bytes = await _key!.read();
            _check();
            _material = ExperimentalRecoveryKitCodec.decode(
              sodium: sodium,
              encoded: _bytes!,
            );
            final vault = _material!.vaultId, envelope = _material!.envelopeId;
            _secret = _material!.takeSecret();
            _material!.dispose();
            _material = null;
            _bytes!.fillRange(0, _bytes!.length, 0);
            _bytes = null;
            await _closeKey();
            _check();
            _state(ExperimentalUserRestorePhase.readingArchive);
            _check();
            prepareArchive?.call(selected, sodium, _secret!, vault, envelope);
            _check();
            final header = await _archive!.inspect();
            _check();
            if (!sodium.memcmp(vault, header.vaultId) ||
                !sodium.memcmp(envelope, header.envelopeId))
              throw const FormatException(
                'Recovery file identities do not match',
              );
            if (lockAfterSelection) {
              await lockExistingWallet();
              _check();
            }
            _port = createFreshPort();
            _publicationHook = createPublicationHook?.call(_port!);
            if (_port!.enrollmentId != null || _port!.storeId != null)
              throw StateError('Restore requires a fresh enrollment port');
            _check();
            _state(ExperimentalUserRestorePhase.restoring);
            _check();
            _restoring = restoreExperimentalDeviceEnrollment(
              sodium: sodium,
              port: _port!,
              recoveryKey: _secret!,
              expectedVaultId: vault,
              expectedSnapshotId: header.formatVersion == 1
                  ? header.snapshotId
                  : null,
              archiveVersion: header.formatVersion,
              expectedEnvelopeId: envelope,
              archive: _archive!.stream(),
              onRecoveryKeyConsumed: () {
                _secret?.dispose();
                _secret = null;
              },
              onEnrollmentCreationAttempted: () => _destinationAttempted = true,
              beforeEnrollmentPublication: _publicationHook,
              registerKeyRevocation: (callback) {
                if (callback != null || _childFailure == null)
                  _child = callback;
                if (_cancelled || _disposed) _revoke();
              },
            );
            _restoring!.ignore();
            _locator = await _restoring!;
            _port = null; // Restore engine joined this exact port's successful close.
            _check();
          }
        }
      }
    } catch (error) {
      if (error is ExperimentalPasswordBackupCancelled &&
          !_destinationAttempted &&
          _locator == null)
        skipped = true;
      else {
        failed = true;
        _record(error);
      }
    }
    try {
      await _cleanup(interrupt: failed || _cancelled);
    } catch (error) {
      _record(error);
      _state(ExperimentalUserRestorePhase.cleanupRequired);
      throw _failure(true);
    }
    if (_uncertain ||
        (_destinationAttempted || _locator != null) && (failed || _cancelled)) {
      _state(ExperimentalUserRestorePhase.reconciliationRequired);
      throw _failure(false);
    }
    if (_cancelled || skipped) {
      _state(ExperimentalUserRestorePhase.cancelled);
      return null;
    }
    if (failed) {
      _state(ExperimentalUserRestorePhase.failed);
      throw _failure(false);
    }
    try {
      _check();
      _state(ExperimentalUserRestorePhase.complete);
      _check();
      return _locator!;
    } catch (error) {
      _record(error);
      _state(ExperimentalUserRestorePhase.reconciliationRequired);
      throw _failure(false);
    }
  }

  Future<void> cancel() {
    if (!_busy &&
        _key == null &&
        _archive == null &&
        _port == null &&
        _pagedCleanup.isEmpty)
      return Future.value();
    if (_cancelling != null) return _cancelling!;
    final result = Completer<void>();
    _cancelling = result.future;
    // Reserve before a root revoker can synchronously reenter cancellation.
    _revoke();
    () async {
      try {
        await _interruptAll();
        try {
          await _running;
        } catch (error) {
          _record(error);
        }
        await _cleanup(interrupt: true);
        _busy = false;
        _state(
          _uncertain || _destinationAttempted || _locator != null
              ? ExperimentalUserRestorePhase.reconciliationRequired
              : ExperimentalUserRestorePhase.cancelled,
        );
        result.complete();
      } catch (error) {
        _record(error);
        _cancelling = null;
        _state(ExperimentalUserRestorePhase.cleanupRequired);
        result.completeError(_failure(true));
      }
    }();
    return result.future;
  }

  Future<void> dispose() async {
    _disposed = true;
    if (_busy || _key != null || _archive != null || _port != null)
      await cancel();
    _wipe();
    if (_wipeFailure != null) throw _wipeFailure!;
  }
}
