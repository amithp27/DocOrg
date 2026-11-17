/// Owned chooser/key/private-export/external-handoff workflow. Generated only.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_preferences.dart';

import 'experimental_archive_acquisition.dart';
import 'experimental_archive_export.dart';
import 'experimental_archive_handoff.dart';
import 'experimental_published_source_acquisition.dart';
import 'experimental_recovery_check.dart';
import 'experimental_recovery_kit.dart';
import 'experimental_password_backup_header.dart';
import 'experimental_wallet_controller.dart';

/// Selected while locked. authorize binds actual fresh native presence/store
/// before long private export; subsequent ciphertext IO uses that generation.
abstract interface class ExperimentalUserBackupTarget
    implements ExperimentalEncryptedArchiveTarget {
  Future<void> authorize();
}

/// Display-only metadata from the selected local provider. Never a filesystem
/// capability, proof of a saved file, or permission to reopen it later.
final class ExperimentalBackupDestinationInfo {
  ExperimentalBackupDestinationInfo({
    required this.provider,
    required this.identifier,
    this.name,
  }) {
    final displayName = name;
    for (final value in [
      provider,
      identifier,
      if (displayName != null) displayName,
    ]) {
      if (value.isEmpty ||
          value.length > 4096 ||
          value.runes.any(
            (r) =>
                r < 32 ||
                (r >= 127 && r <= 159) ||
                r == 0x2028 ||
                r == 0x2029 ||
                (r >= 0x202a && r <= 0x202e) ||
                (r >= 0x2066 && r <= 0x2069),
          )) {
        throw const FormatException('Backup destination display bounds');
      }
    }
  }
  final String provider, identifier;
  final String? name;
}

abstract interface class ExperimentalBackupTargetLocation {
  ExperimentalBackupDestinationInfo? get destinationInfo;
}

typedef ExperimentalBackupPublishedSourceFactory =
    Future<ExperimentalPublishedArchiveSource> Function({
      required ExperimentalExportReceipt receipt,
      required bool Function() isCurrent,
      required void Function(ExperimentalPublishedArchiveSource) registerOwner,
    });

enum ExperimentalUserBackupPhase {
  idle,
  choosingTarget,
  choosingKey,
  unlocking,
  checkingKey,
  exporting,
  acquiringSource,
  copying,
  complete,
  cancelled,
  failed,
  reconciliationRequired,
  cleanupRequired,
}

final class ExperimentalUserBackupFailure implements Exception {
  ExperimentalUserBackupFailure({
    required this.privatePublicationUncertain,
    required this.externalWriteAttempted,
    required this.externalReadbackVerified,
    required this.cleanupRequired,
  });
  final bool privatePublicationUncertain,
      externalWriteAttempted,
      externalReadbackVerified,
      cleanupRequired;
  @override
  String toString() => cleanupRequired
      ? 'Backup cleanup must finish before replacement'
      : privatePublicationUncertain || externalWriteAttempted
      ? 'Backup may have been saved; check the selected file'
      : 'Backup did not finish; the existing wallet has been kept';
}

/// One shot. BOTH user choices finish locked, before reading any secret. Fresh
/// unlock, bind target, prove saved kit, protected private export, revoke copies,
/// acquire exact published source, independent external copy/readback and join
/// all closes before success. No partial/legacy snapshot as complete history.
final class ExperimentalUserBackup {
  ExperimentalUserBackup({
    required this.wallet,
    required this.chooseTarget,
    required this.chooseKey,
    required this.cancelTargetSelection,
    required this.cancelKeySelection,
    required this.waitForForeground,
    required this.createPrivateDestination,
    required this.createPublishedSource,
    this.onChanged,
    this.reauthenticate = true,
  });
  final bool reauthenticate;
  final ExperimentalWalletController wallet;
  final Future<ExperimentalUserBackupTarget?> Function() chooseTarget;
  final Future<ExperimentalKitSource?> Function() chooseKey;
  final Future<void> Function() cancelTargetSelection,
      cancelKeySelection,
      waitForForeground;
  final ExperimentalArchiveDestinationFactory createPrivateDestination;
  final ExperimentalBackupPublishedSourceFactory createPublishedSource;
  final void Function()? onChanged;
  ExperimentalUserBackupTarget? _target;
  ExperimentalBackupDestinationInfo? _destinationInfo;
  ExperimentalBackupDestinationInfo? get destinationInfo => _destinationInfo;
  ExperimentalKitSource? _keySource;
  ExperimentalAcquiredPublishedSource? _published;
  ExperimentalArchiveHandoff? _handoff;
  Uint8List? _bytes;
  ExperimentalRecoveryKitMaterial? _material;
  SecureKey? _secret;
  Object? _wipeError;
  void Function()? _detach;
  ExperimentalWalletAction? _action;
  ExperimentalExportReceipt? _privateReceipt;
  Future<ExperimentalExportReceipt>? _privateExport;
  final _revoked = Completer<void>();
  Future<bool>? _running;
  Future<void>? _interrupting, _cancelling, _keyInterrupt;
  bool _busy = false,
      _cancelled = false,
      _disposed = false,
      _privateUncertain = false,
      _externalWrite = false,
      _externalVerified = false;
  ExperimentalUserBackupPhase _phase = ExperimentalUserBackupPhase.idle;
  ExperimentalUserBackupPhase get phase => _phase;
  bool get isBusy => _busy;
  bool get awaitingExternalSelection =>
      _busy &&
      !_cancelled &&
      {
        ExperimentalUserBackupPhase.choosingTarget,
        ExperimentalUserBackupPhase.choosingKey,
      }.contains(_phase);
  bool get privateBackupPrepared => _privateReceipt != null;
  VerifiedBackupReceipt? _verifiedBackupReceipt;

  /// Available only after external readback and every owned cleanup succeeds.
  /// A prepared private archive or a key-only check never creates this receipt.
  VerifiedBackupReceipt? get verifiedBackupReceipt => _verifiedBackupReceipt;
  void _state(ExperimentalUserBackupPhase phase) {
    _phase = phase;
    try {
      onChanged?.call();
    } catch (_) {
      /* Observer cannot defeat cleanup. */
    }
  }

  void _check({bool authenticated = false}) {
    if (_cancelled || _disposed) throw StateError('Backup action revoked');
    if (authenticated)
      wallet.requireAction(
        _action ?? (throw StateError('Backup action unavailable')),
      );
  }

  ExperimentalUserBackupFailure _failure(bool cleanup) =>
      ExperimentalUserBackupFailure(
        privatePublicationUncertain: _privateUncertain,
        externalWriteAttempted: _externalWrite,
        externalReadbackVerified: _externalVerified,
        cleanupRequired: cleanup,
      );
  void _wipe() {
    Object? error;
    try {
      _material?.dispose();
      _material = null;
    } catch (problem) {
      error = problem;
    }
    try {
      _secret?.dispose();
      _secret = null;
    } catch (problem) {
      error ??= problem;
    }
    try {
      _bytes?.fillRange(0, _bytes!.length, 0);
      _bytes = null;
    } catch (problem) {
      error ??= problem;
    }
    _wipeError = error;
  }

  void _record(Object error) {
    if (error is ExperimentalExportFailure && error.publicationAttempted)
      _privateUncertain = true;
    if (error is ExperimentalArchiveHandoffFailure) {
      _externalWrite |= error.writeAttempted;
      _externalVerified |= error.readbackVerified;
    }
  }

  Future<void> _interruptKey() {
    final owner = _keySource;
    if (owner == null) return Future.value();
    final pending = _keyInterrupt;
    if (pending != null) return pending;
    final result = Completer<void>();
    _keyInterrupt = result.future;
    () async {
      try {
        await owner.interrupt();
        result.complete();
      } catch (error, trace) {
        _keyInterrupt = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> _interruptAll() {
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<void>();
    _interrupting = result.future;
    () async {
      final errors = <Object>[];
      Future<void> settle(Future<void> Function() task) async {
        try {
          await task();
        } catch (error) {
          _record(error);
          errors.add(error);
        }
      }

      // Signal EVERY source/destination/root/chooser before joining any stalled
      // operation. Session owns private publication cleanup and source pins.
      await Future.wait([
        settle(cancelTargetSelection),
        settle(cancelKeySelection),
        settle(wallet.lock),
        if (_keySource != null) settle(_interruptKey),
        if (_published != null) settle(_published!.interrupt),
        if (_handoff != null) settle(_handoff!.cancel),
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
    final source = _keySource;
    if (source == null) return;
    await source.close();
    if (identical(_keySource, source)) _keySource = null;
  }

  Future<void> _settlePrivate() async {
    final pending = _privateExport;
    if (pending == null) return;
    try {
      _privateReceipt ??= await pending;
    } catch (error) {
      _record(error);
    }
  }

  Future<void> _cleanup({required bool interrupt}) async {
    _wipe();
    if (interrupt || _wipeError != null) await _interruptAll();
    await _settlePrivate();
    await _closeKey();
    final handoff = _handoff;
    if (handoff != null && handoff.isBusy) await handoff.cancel();
    // Native clients close idempotently. Failed target close retains published
    // source/lease until exact retry; neither close offers deletion authority.
    if (_target != null) {
      await _target!.close();
      _target = null;
    }
    if (_published != null) {
      await _published!.close();
      _published = null;
    }
    if (_wipeError != null) throw _wipeError!;
    _detach?.call();
    _detach = null;
  }

  Future<bool> start() {
    if (_disposed ||
        _running != null ||
        _busy ||
        !{
          ExperimentalWalletPhase.ready,
          ExperimentalWalletPhase.locked,
        }.contains(wallet.phase)) {
      throw StateError('Finish the previous wallet operation');
    }
    _busy = true;
    final result = Completer<bool>();
    _running = result.future;
    () async {
      try {
        final saved = await _perform();
        _busy = false;
        result.complete(saved);
      } catch (error, trace) {
        if (_phase != ExperimentalUserBackupPhase.cleanupRequired)
          _busy = false;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<bool> _perform() async {
    var failed = false, skipped = false;
    try {
      if (reauthenticate) await wallet.lock();
      _check();
      final sodium = await SodiumSumoInit.init();
      _check();
      _state(ExperimentalUserBackupPhase.choosingTarget);
      _check();
      _target = await chooseTarget();
      _check();
      if (_target == null)
        skipped = true;
      else {
        // Activity results can precede onResume. Keep the wallet locked and
        // wait before launching the second foreground-only system picker.
        await Future.any<void>([waitForForeground(), _revoked.future]);
        _check();
        _state(ExperimentalUserBackupPhase.choosingKey);
        _check();
        _keySource = await chooseKey();
        _check();
        if (_keySource == null)
          skipped = true;
        else {
          await Future.any<void>([waitForForeground(), _revoked.future]);
          _check();
          _state(ExperimentalUserBackupPhase.unlocking);
          _check();
          if (reauthenticate || wallet.phase == ExperimentalWalletPhase.locked)
            await wallet.unlock();
          _check();
          final listing = wallet.reviewedListing;
          if (listing == null || wallet.phase != ExperimentalWalletPhase.ready)
            throw StateError('Wallet not ready');
          _action = wallet.beginAction();
          _detach = wallet.registerTransientRevocation(() {
            _wipe();
            _interruptKey().ignore();
            if (_wipeError != null) throw _wipeError!;
          });
          await _target!.authorize();
          _check(authenticated: true);
          final located = _target;
          if (located is ExperimentalBackupTargetLocation)
            _destinationInfo = (located as ExperimentalBackupTargetLocation).destinationInfo;
          _state(ExperimentalUserBackupPhase.checkingKey);
          _check(authenticated: true);
          _bytes = await _keySource!.read();
          _check(authenticated: true);
          if (_bytes!.length != ExperimentalRecoveryKitCodec.encodedBytes)
            throw const FormatException('Backup key bounds');
          await wallet.verifySavedRecoveryKit(
            reviewedHead: listing.head,
            encodedKit: _bytes!,
            action: _action!,
          );
          _check(authenticated: true);
          _material = ExperimentalRecoveryKitCodec.decode(
            sodium: sodium,
            encoded: _bytes!,
          );
          final vault = _material!.vaultId, identity = _material!.envelopeId;
          _secret = _material!.takeSecret();
          _material!.dispose();
          _material = null;
          _bytes!.fillRange(0, _bytes!.length, 0);
          _bytes = null;
          final entries = wallet.reviewedListing?.recovery?.entries
              .where(
                (entry) =>
                    sodium.memcmp(entry.vaultId, vault) &&
                    sodium.memcmp(entry.envelopeId, identity),
              )
              .toList();
          if (entries == null || entries.length != 1)
            throw StateError('Registered backup key unavailable');
          await _closeKey();
          _check(authenticated: true);
          _state(ExperimentalUserBackupPhase.exporting);
          _check(authenticated: true);
          _privateExport = wallet.exportRetainedArchive(
            reviewedHead: listing.head,
            action: _action!,
            recoveryKey: _secret!,
            envelopeId: identity,
            recoveryEnvelope: entries.single.recoveryEnvelope,
            createDestination: createPrivateDestination,
          );
          _privateExport!.ignore();
          _wipe();
          if (_wipeError != null)
            throw _wipeError!; // Session took its opaque copy before awaiting.
          final receipt = await _privateExport!;
          _privateReceipt = receipt;
          _check(authenticated: true);
          _state(ExperimentalUserBackupPhase.acquiringSource);
          _check(authenticated: true);
          final published = _published = ExperimentalAcquiredPublishedSource(
            isCurrent: () =>
                !_cancelled &&
                !_disposed &&
                _action != null &&
                wallet.isCurrentAction(_action!),
            create: ({required isCurrent, required registerOwner}) =>
                createPublishedSource(
                  receipt: receipt,
                  isCurrent: isCurrent,
                  registerOwner: registerOwner,
                ),
          );
          await published.acquire();
          _check(authenticated: true);
          final handoff = _handoff = ExperimentalArchiveHandoff(
            sodium: sodium,
            source: published,
            target: _target!,
            expected: receipt,
            isCurrent: () =>
                !_cancelled && !_disposed && wallet.isCurrentAction(_action!),
          );
          _state(ExperimentalUserBackupPhase.copying);
          _check(authenticated: true);
          await handoff.start();
          _target = null; // Handoff already joined these exact owners.
          _published = null;
          _handoff = null;
          _externalWrite = true;
          _externalVerified = true;
          _check(authenticated: true);
        }
      }
    } catch (error) {
      if (error is ExperimentalPasswordBackupCancelled &&
          !_externalWrite &&
          !_privateUncertain)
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
      _state(ExperimentalUserBackupPhase.cleanupRequired);
      throw _failure(true);
    }
    if (_privateUncertain || _externalWrite && (failed || _cancelled)) {
      _state(ExperimentalUserBackupPhase.reconciliationRequired);
      throw _failure(false);
    }
    if (_cancelled || skipped) {
      _state(ExperimentalUserBackupPhase.cancelled);
      return false;
    }
    if (failed) {
      _state(ExperimentalUserBackupPhase.failed);
      throw _failure(false);
    }
    try {
      _check(authenticated: true);
      _state(ExperimentalUserBackupPhase.complete);
      _check(authenticated: true);
      final receipt = _privateReceipt;
      if (!_externalVerified || receipt == null) {
        throw StateError('Verified backup receipt unavailable');
      }
      _verifiedBackupReceipt = VerifiedBackupReceipt(
        verifiedAtUtc: DateTime.now().toUtc(),
        archiveDigest: receipt.digest
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join(),
      );
      return true;
    } catch (error) {
      _record(error);
      _state(
        _externalWrite
            ? ExperimentalUserBackupPhase.reconciliationRequired
            : ExperimentalUserBackupPhase.failed,
      );
      throw _failure(false);
    }
  }

  Future<void> cancel() {
    if (!_busy && _target == null && _keySource == null && _published == null)
      return Future.value();
    _cancelled = true;
    _wipe();
    if (!_revoked.isCompleted) _revoked.complete();
    return _cancelling ??= _cancel();
  }

  Future<void> _cancel() async {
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
        _privateUncertain || _externalWrite
            ? ExperimentalUserBackupPhase.reconciliationRequired
            : ExperimentalUserBackupPhase.cancelled,
      );
    } catch (error) {
      _record(error);
      _cancelling = null;
      _state(ExperimentalUserBackupPhase.cleanupRequired);
      throw _failure(true);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    if (_busy || _target != null || _keySource != null || _published != null)
      await cancel();
    _wipe();
    if (_wipeError != null) throw _wipeError!;
    _detach?.call();
    _detach = null;
  }
}
