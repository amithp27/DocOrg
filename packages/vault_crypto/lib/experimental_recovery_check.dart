/// Portable, owned saved-key check. Generated-data candidate only.
library;

import 'dart:async';
import 'dart:typed_data';

import 'experimental_recovery_kit.dart';
import 'experimental_wallet_controller.dart';

/// Read-only selected key source. Read only after fresh native authentication;
/// return one OWNED MUTABLE159-byte copy after joined reader close. No write,
/// persisted permission, caller path/URI or storage fallback capability.
abstract interface class ExperimentalKitSource {
  Future<Uint8List> read();
  Future<void> interrupt();
  Future<void> close();
}

enum ExperimentalRecoveryCheckPhase {
  idle,
  choosing,
  unlocking,
  checking,
  complete,
  cancelled,
  failed,
  cleanupRequired,
}

final class ExperimentalRecoveryCheckCleanupRequired implements Exception {
  @override
  String toString() => 'Saved-key check cleanup must finish before replacement';
}

/// One shot. Lock, choose without secret, foreground/fresh unlock, read and prove
/// inside private session, then join source close before reporting true. False
/// means picker/user cancellation. Failure never creates a key or changes data.
final class ExperimentalRecoveryCheck {
  ExperimentalRecoveryCheck({
    required this.wallet,
    required this.chooseSource,
    required this.cancelSelection,
    required this.waitForForeground,
    this.onChanged,
    this.reauthenticate = true,
  });
  final bool reauthenticate;
  final ExperimentalWalletController wallet;
  final Future<ExperimentalKitSource?> Function() chooseSource;
  final Future<void> Function() cancelSelection, waitForForeground;
  final void Function()? onChanged;
  ExperimentalKitSource? _source;
  Uint8List? _bytes;
  Object? _wipeError;
  void Function()? _detach;
  final _revoked = Completer<void>();
  Future<bool>? _running;
  Future<void>? _cancelling, _interrupting, _sourceInterrupt;
  bool _busy = false, _cancelled = false, _disposed = false;
  ExperimentalRecoveryCheckPhase _phase = ExperimentalRecoveryCheckPhase.idle;
  ExperimentalRecoveryCheckPhase get phase => _phase;
  bool get isBusy => _busy;
  bool get awaitingExternalSelection =>
      _busy && !_cancelled && _phase == ExperimentalRecoveryCheckPhase.choosing;
  void _state(ExperimentalRecoveryCheckPhase state) {
    _phase = state;
    try {
      onChanged?.call();
    } catch (_) {
      /* Observer cannot defeat cleanup. */
    }
  }

  void _check() {
    if (_cancelled || _disposed) throw StateError('Saved-key check revoked');
  }

  void _wipe() {
    try {
      _bytes?.fillRange(0, _bytes!.length, 0);
      _bytes = null;
      _wipeError = null;
    } catch (error) {
      _wipeError = error; // Retain this exact buffer and revoker until retry.
    }
  }

  Future<void> _interruptSource() {
    final owner = _source;
    if (owner == null) return Future.value();
    final pending = _sourceInterrupt;
    if (pending != null) return pending;
    final result = Completer<void>();
    _sourceInterrupt = result.future;
    () async {
      try {
        await owner.interrupt();
        result.complete();
      } catch (error, trace) {
        _sourceInterrupt = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> _closeSource() async {
    final owner = _source;
    if (owner == null) return;
    await owner.close();
    if (identical(_source, owner)) _source = null;
  }

  Future<void> _interruptAll() {
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<void>();
    _interrupting = result.future;
    () async {
      final failures = <Object>[];
      Future<void> settle(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          failures.add(error);
        }
      }

      await Future.wait([
        settle(cancelSelection),
        settle(wallet.lock),
        if (_source != null) settle(_interruptSource),
      ]);
      if (failures.isEmpty) {
        result.complete();
      } else {
        _interrupting = null;
        result.completeError(ExperimentalRecoveryCheckCleanupRequired());
      }
    }();
    return result.future;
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
        result.complete(await _perform());
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<bool> _perform() async {
    Object? failure;
    ExperimentalWalletAction? verifiedAction;
    var verified = false;
    try {
      if (reauthenticate) await wallet.lock();
      _check();
      _state(ExperimentalRecoveryCheckPhase.choosing);
      _check();
      _source = await chooseSource();
      _check();
      if (_source == null) {
        _state(ExperimentalRecoveryCheckPhase.cancelled);
      } else {
        await Future.any<void>([waitForForeground(), _revoked.future]);
        _check();
        _state(ExperimentalRecoveryCheckPhase.unlocking);
        _check();
        if (reauthenticate || wallet.phase == ExperimentalWalletPhase.locked)
          await wallet.unlock();
        _check();
        final listing = wallet.reviewedListing;
        if (listing == null || wallet.phase != ExperimentalWalletPhase.ready) {
          throw StateError('Wallet not ready');
        }
        final action = wallet.beginAction();
        _detach = wallet.registerTransientRevocation(() {
          _wipe();
          _interruptSource().ignore();
          if (_wipeError != null) throw _wipeError!;
        });
        _state(ExperimentalRecoveryCheckPhase.checking);
        _check();
        // Do not race away from a source read: its late secret copy remains ours
        // until read settles. Trusted interrupt MUST join its pending IO.
        _bytes = await _source!.read();
        _check();
        if (_bytes!.length != ExperimentalRecoveryKitCodec.encodedBytes) {
          throw const FormatException('Saved-key input bounds');
        }
        await wallet.verifySavedRecoveryKit(
          reviewedHead: listing.head,
          encodedKit: _bytes!,
          action: action,
        );
        _check();
        wallet.requireAction(action);
        verifiedAction = action;
        verified = true;
      }
    } catch (error) {
      failure = error;
    } finally {
      _wipe();
      try {
        if (failure != null || _cancelled || _wipeError != null)
          await _interruptAll();
        await _closeSource();
        if (_wipeError != null) throw _wipeError!;
        _detach?.call();
        _detach = null;
        _busy = false;
      } catch (_) {
        // Preserve source and exact failed cleanup. No success or replacement.
        try {
          await wallet.lock();
        } catch (_) {
          /* Keep native ownership. */
        }
        _state(ExperimentalRecoveryCheckPhase.cleanupRequired);
        throw ExperimentalRecoveryCheckCleanupRequired();
      }
    }
    if (_cancelled) {
      _state(ExperimentalRecoveryCheckPhase.cancelled);
      return false;
    }
    if (failure != null) {
      _state(ExperimentalRecoveryCheckPhase.failed);
      throw failure;
    }
    if (verified) {
      try {
        _check();
        wallet.requireAction(verifiedAction!);
        _state(ExperimentalRecoveryCheckPhase.complete);
        _check();
        wallet.requireAction(verifiedAction);
      } catch (error) {
        if (_cancelled) {
          _state(ExperimentalRecoveryCheckPhase.cancelled);
          return false;
        }
        _state(ExperimentalRecoveryCheckPhase.failed);
        rethrow;
      }
    } else {
      _state(ExperimentalRecoveryCheckPhase.cancelled);
    }
    return verified;
  }

  Future<void> cancel() {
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
      } catch (_) {
        /* Cleanup retried below. */
      }
      await _closeSource();
      if (_wipeError != null) throw _wipeError!;
      _detach?.call();
      _detach = null;
      _busy = false;
      _state(ExperimentalRecoveryCheckPhase.cancelled);
    } catch (_) {
      _cancelling = null;
      _state(ExperimentalRecoveryCheckPhase.cleanupRequired);
      rethrow;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    if (_busy || _source != null) await cancel();
    _wipe();
    _detach?.call();
    _detach = null;
  }
}
