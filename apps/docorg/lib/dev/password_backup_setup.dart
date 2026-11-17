import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:vault_crypto/experimental_recovery_candidate.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../widgets/backup_password_dialog.dart';

final class DocSafePasswordSetupNeedsReview implements Exception {
  @override
  String toString() =>
      'Password setup may have finished; verify before replacement';
}

/// Password configuration is private encrypted wallet metadata, not a backup.
/// Cancel joins an uninterruptible KDF/possible publication before releasing
/// this owner; it never resets, overwrites or removes an older registration.
final class DocSafePasswordBackupSetup {
  DocSafePasswordBackupSetup({
    required this.wallet,
    required this.context,
    required this.isCurrent,
    required this.changed,
    this.requestPassword,
    this.cancelPasswordRequest,
  });
  final ExperimentalWalletController wallet;
  final BuildContext Function() context;
  final bool Function() isCurrent;
  final VoidCallback changed;
  final Future<DocSafeBackupPasswordInput?> Function()? requestPassword;
  final Future<void> Function()? cancelPasswordRequest;
  final _prompt = DocSafeBackupPasswordPrompt();
  DocSafeBackupPasswordInput? _input;
  ExperimentalRecoveryKitCandidate? _candidate;
  Future<bool>? _running;
  Future<void>? _cancelling;
  bool _busy = false,
      _cancelled = false,
      _registering = false,
      _verified = false;
  bool _cleanupRequired = false;
  bool get isBusy => _busy;
  bool get cleanupRequired => _cleanupRequired;
  bool get needsReview => _registering && !_verified;
  void _check() {
    if (_cancelled || !isCurrent()) throw StateError('Password setup revoked');
  }

  void _release() {
    try {
      _input?.dispose();
      _input = null;
      _candidate?.dispose();
      _candidate = null;
      _cleanupRequired = false;
      _busy = false;
    } catch (_) {
      _cleanupRequired = true;
      _busy = true;
      rethrow;
    } finally {
      try {
        changed();
      } catch (_) {
        /* UI cannot own cleanup. */
      }
    }
  }

  Future<bool> start() {
    if (_running != null || _cancelled) {
      throw StateError('Password setup already used');
    }
    _busy = true;
    final pending = _running = _perform();
    pending.ignore();
    return pending;
  }

  Future<bool> _perform() async {
    try {
      _input =
          await (requestPassword?.call() ??
              _prompt.show(context(), creating: true));
      if (_input == null) return false;
      _check();
      final listing = wallet.reviewedListing;
      if (listing == null || wallet.phase != ExperimentalWalletPhase.ready) {
        throw StateError('Unlock before password setup');
      }
      final action = wallet.beginAction();
      final candidate = _candidate = await wallet.createRecoveryKitCandidate(
        reviewedHead: listing.head,
        action: action,
      );
      _check();
      await wallet.protectRecoveryKitCandidate(
        candidate: candidate,
        password: _input!.password,
        hint: _input!.hint,
        action: action,
      );
      _check();
      final protected = candidate.passwordBackupHeader!,
          identity = candidate.envelopeId;
      _registering = true;
      await wallet.registerRecoveryKitCandidate(
        candidate: candidate,
        action: action,
      );
      _check();
      // The controller independently reopens/authenticates the committed head
      // before publishing its listing. Compare exactly the ciphertext whose
      // password/secret roundtrip was proved before registration.
      _check();
      final entries = wallet.reviewedListing?.recovery?.entries
          .where((e) => listEquals(e.envelopeId, identity))
          .toList();
      final returned = entries?.length == 1
          ? entries!.single.passwordBackupHeader
          : null;
      if (returned == null || !listEquals(returned, protected)) {
        throw DocSafePasswordSetupNeedsReview();
      }
      _verified = true;
      return true;
    } catch (_) {
      if (needsReview) throw DocSafePasswordSetupNeedsReview();
      if (_cancelled) return false;
      rethrow;
    } finally {
      _release();
    }
  }

  Future<void> cancel() {
    _cancelled = true;
    return _cancelling ??= () async {
      try {
        await Future.wait([
          _prompt.cancel(),
          if (cancelPasswordRequest != null) cancelPasswordRequest!(),
        ]);
        try {
          await _running;
        } catch (_) {
          /* Setup caller owns review/failure. */
        }
        _release();
      } catch (_) {
        _cancelling = null;
        rethrow;
      }
    }();
  }
}
