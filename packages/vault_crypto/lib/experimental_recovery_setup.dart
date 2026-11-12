/// Portable owned recovery setup; native saving/presence admission is separate.
library;

import 'dart:async';
import 'dart:typed_data';

import 'experimental_recovery_candidate.dart';
import 'experimental_recovery_kit.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_controller.dart';

/// One NEW user-chosen kit file. Save consumes/copies its secret argument before
/// return, syncs/closes the writer; readback independently reopens saved bytes,
/// closes its reader and returns an OWNED MUTABLE copy (never a framework view).
/// Native write/read must bind actual fresh presence and the live enrolled-store
/// generation. Interrupt requests cancellation before joining pending IO; close
/// joins all handles and remains retryable. Never overwrite/delete an older key.
abstract interface class ExperimentalKitDestination {
  Future<void> save(Uint8List plaintextKit);
  Future<Uint8List> readback();
  Future<void> interrupt();
  Future<void> close();
}

enum ExperimentalRecoverySetupPhase {
  idle,
  choosing,
  unlocking,
  preparing,
  saving,
  checking,
  registering,
  complete,
  cancelled,
  failed,
  reconciliationRequired,
  cleanupRequired,
}

enum ExperimentalRecoverySetupOutcome { saved, cancelled }

final class ExperimentalRecoverySetupCleanupRequired implements Exception {
  ExperimentalRecoverySetupCleanupRequired(
    this.cause, {
    required this.registrationMayHaveCommitted,
  });
  final Object cause;
  final bool registrationMayHaveCommitted;
  @override
  String toString() => 'Recovery setup cleanup must finish before replacement';
}

/// One-shot setup. Choose destination while locked, THEN foreground/fresh vault
/// unlock and secret generation. No unlocking secret crosses the system picker.
/// A cancelled/late target is still owned and closed. Native cancelSelection
/// MUST join pending chooser/allocation, not merely forget its callback.
final class ExperimentalRecoverySetup {
  ExperimentalRecoverySetup({
    required this.wallet,
    required this.chooseDestination,
    required this.cancelSelection,
    required this.waitForForeground,
    this.onChanged,
    this.reauthenticate = true,
  });
  final bool reauthenticate;
  final ExperimentalWalletController wallet;
  final Future<ExperimentalKitDestination?> Function() chooseDestination;
  final Future<void> Function() cancelSelection, waitForForeground;
  final void Function()? onChanged;
  ExperimentalKitDestination? _destination;
  ExperimentalRecoveryKitCandidate? _candidate;
  Uint8List? _plaintext, _readback;
  Future<ExperimentalRecoverySetupOutcome>? _running;
  Future<void>? _cancelling, _interrupting;
  Future<void>? _destinationInterrupt;
  void Function()? _detachRevocation;
  Object? _wipeError;
  final _revoked = Completer<void>();
  ExperimentalRecoverySetupPhase _phase = ExperimentalRecoverySetupPhase.idle;
  bool _busy = false,
      _disposed = false,
      _cancelled = false,
      _registrationStarted = false,
      _interruptFailed = false;
  ExperimentalRecoverySetupPhase get phase => _phase;
  bool get isBusy => _busy;
  bool get awaitingExternalSelection =>
      _busy && _phase == ExperimentalRecoverySetupPhase.choosing && !_cancelled;
  void _state(ExperimentalRecoverySetupPhase value) {
    _phase = value;
    try {
      onChanged?.call();
    } catch (_) {
      /* Rendering cannot defeat cleanup. */
    }
  }

  void _check() {
    if (_disposed || _cancelled) throw StateError('Recovery setup revoked');
  }

  void _wipe() {
    Object? failure;
    try {
      _candidate?.dispose();
      _candidate = null;
    } catch (error) {
      failure = error;
    }
    try {
      _plaintext?.fillRange(0, _plaintext!.length, 0);
      _plaintext = null;
    } catch (error) {
      failure ??= error;
    }
    try {
      _readback?.fillRange(0, _readback!.length, 0);
      _readback = null;
    } catch (error) {
      failure ??= error;
    }
    _wipeError = failure;
  }

  Future<ExperimentalRecoverySetupOutcome> start() {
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
    final result = Completer<ExperimentalRecoverySetupOutcome>();
    _running = result.future;
    () async {
      try {
        result.complete(await _perform());
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> _closeDestination() async {
    final owner = _destination;
    if (owner == null) return;
    await owner.close();
    if (identical(_destination, owner)) _destination = null;
  }

  Future<void> _interruptDestination() {
    final owner = _destination;
    if (owner == null) return Future.value();
    final pending = _destinationInterrupt;
    if (pending != null) return pending;
    final result = Completer<void>();
    _destinationInterrupt = result.future;
    () async {
      try {
        await owner.interrupt();
        result.complete();
      } catch (error, trace) {
        _destinationInterrupt = null;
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
          errors.add(error);
        }
      }

      await Future.wait([
        settle(cancelSelection),
        settle(wallet.lock),
        if (_destination != null) settle(_interruptDestination),
      ]);
      if (errors.isEmpty) {
        _interruptFailed = false;
        result.complete();
      } else {
        _interruptFailed = true;
        _interrupting = null;
        result.completeError(
          ExperimentalRecoverySetupCleanupRequired(
            errors,
            registrationMayHaveCommitted: _registrationStarted,
          ),
        );
      }
    }();
    return result.future;
  }

  Future<ExperimentalRecoverySetupOutcome> _perform() async {
    Object? operationError;
    var outcome = ExperimentalRecoverySetupOutcome.cancelled;
    try {
      if (reauthenticate) await wallet.lock();
      _check();
      _state(ExperimentalRecoverySetupPhase.choosing);
      _check();
      _destination = await chooseDestination();
      _check();
      final destination = _destination;
      if (destination == null)
        return ExperimentalRecoverySetupOutcome.cancelled;
      await Future.any<void>([waitForForeground(), _revoked.future]);
      _check();
      _state(ExperimentalRecoverySetupPhase.unlocking);
      _check();
      if (reauthenticate || wallet.phase == ExperimentalWalletPhase.locked)
        await wallet.unlock();
      _check();
      final listing = wallet.reviewedListing;
      if (listing == null || wallet.phase != ExperimentalWalletPhase.ready)
        throw StateError('Wallet not ready');
      final action = wallet.beginAction();
      _detachRevocation = wallet.registerTransientRevocation(() {
        _wipe();
        _interruptDestination().ignore();
        if (_wipeError != null)
          throw StateError('Transient recovery secret cleanup failed');
      });
      _state(ExperimentalRecoverySetupPhase.preparing);
      _check();
      wallet.requireAction(action);
      final candidate = await wallet.createRecoveryKitCandidate(
        reviewedHead: listing.head,
        action: action,
      );
      _candidate = candidate;
      _check();
      wallet.requireAction(action);
      _plaintext = candidate.encodeForSave();
      _state(ExperimentalRecoverySetupPhase.saving);
      _check();
      try {
        await destination.save(_plaintext!);
      } finally {
        _plaintext?.fillRange(0, _plaintext!.length, 0);
        _plaintext = null;
      }
      _check();
      wallet.requireAction(action);
      _state(ExperimentalRecoverySetupPhase.checking);
      _check();
      _readback = await destination.readback();
      _check();
      wallet.requireAction(action);
      try {
        if (_readback!.length != ExperimentalRecoveryKitCodec.encodedBytes)
          throw const FormatException('Recovery key bounds');
        candidate.checkSavedCopy(_readback!);
      } finally {
        _readback?.fillRange(0, _readback!.length, 0);
        _readback = null;
      }
      _state(ExperimentalRecoverySetupPhase.registering);
      _check();
      _registrationStarted = true;
      await wallet.registerRecoveryKitCandidate(
        candidate: candidate,
        action: action,
      );
      if (_cancelled || _disposed)
        throw ExperimentalCommitOutcomeUnknown(
          StateError('Registration acknowledgement revoked'),
        );
      outcome = ExperimentalRecoverySetupOutcome.saved;
      return outcome;
    } catch (error) {
      operationError = error;
      _wipe();
      await _interruptAll();
      if ((_cancelled || _disposed) && !_registrationStarted)
        return ExperimentalRecoverySetupOutcome.cancelled;
      _state(
        _registrationStarted
            ? ExperimentalRecoverySetupPhase.reconciliationRequired
            : ExperimentalRecoverySetupPhase.failed,
      );
      rethrow;
    } finally {
      _wipe();
      if (_wipeError == null) {
        _detachRevocation?.call();
        _detachRevocation = null;
      }
      try {
        if (_wipeError != null)
          throw StateError('Recovery secret cleanup remains unresolved');
        if (_interruptFailed)
          throw StateError('Unjoined recovery IO interruption');
        await _closeDestination();
        if (_cancelling == null) _busy = false;
        if (operationError == null)
          _state(
            outcome == ExperimentalRecoverySetupOutcome.saved
                ? ExperimentalRecoverySetupPhase.complete
                : ExperimentalRecoverySetupPhase.cancelled,
          );
      } catch (cleanup) {
        _busy = true;
        Object? interruption;
        try {
          await _interruptAll();
        } catch (error) {
          interruption = error;
        }
        _state(ExperimentalRecoverySetupPhase.cleanupRequired);
        throw ExperimentalRecoverySetupCleanupRequired((
          operation: operationError,
          cleanup: cleanup,
          interruption: interruption,
        ), registrationMayHaveCommitted: _registrationStarted);
      }
    }
  }

  Future<void> cancel() {
    final existing = _cancelling;
    if (existing != null) return existing;
    if (!_busy && _destination == null) return Future.value();
    final result = Completer<void>();
    _cancelling = result.future;
    _cancelled = true;
    if (!_revoked.isCompleted) _revoked.complete();
    _wipe();
    () async {
      try {
        await _interruptAll();
        try {
          await _running;
        } catch (_) {
          /* Caller owns operation result. */
        }
        _wipe();
        if (_wipeError != null)
          throw ExperimentalRecoverySetupCleanupRequired(
            _wipeError!,
            registrationMayHaveCommitted: _registrationStarted,
          );
        _detachRevocation?.call();
        _detachRevocation = null;
        await _closeDestination();
        _busy = false;
        _state(
          _registrationStarted
              ? ExperimentalRecoverySetupPhase.reconciliationRequired
              : ExperimentalRecoverySetupPhase.cancelled,
        );
        result.complete();
      } catch (error, trace) {
        _state(ExperimentalRecoverySetupPhase.cleanupRequired);
        result.completeError(error, trace);
      } finally {
        _cancelling = null;
      }
    }();
    return result.future;
  }

  Future<void> dispose() {
    _disposed = true;
    return cancel();
  }
}
