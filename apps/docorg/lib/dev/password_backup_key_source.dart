import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';

import '../widgets/backup_password_dialog.dart';

/// UI/worker owner for one backup/restore password. The archive has its own
/// owner: normal key close must not close that stream before restore reads it.
final class DocSafePasswordBackupKeySource implements ExperimentalKitSource {
  DocSafePasswordBackupKeySource({
    required this.context,
    required this.isCurrent,
    required this.readHint,
    required this.unlock,
    this.interruptInput,
  });
  final BuildContext Function() context;
  final bool Function() isCurrent;
  final Future<String> Function() readHint;
  final Future<Uint8List> Function(Uint8List) unlock;
  final Future<void> Function()? interruptInput;
  final _prompt = DocSafeBackupPasswordPrompt();
  DocSafeBackupPasswordInput? _credential;
  Future<Uint8List>? _running;
  Future<void>? _closing, _interrupting;
  bool _revoked = false, _closed = false;

  void _check() {
    if (_revoked || _closed || !isCurrent()) {
      throw StateError('Password backup input revoked');
    }
  }

  @override
  Future<Uint8List> read() {
    _check();
    if (_running != null) throw StateError('Password input already read');
    final pending = _running = _read();
    pending.ignore();
    return pending;
  }

  Future<Uint8List> _read() async {
    final hint = await readHint();
    _check();
    String? error;
    while (true) {
      final credential = _credential = await _prompt.show(
        context(),
        creating: false,
        publicHint: hint,
        errorMessage: error,
      );
      try {
        _check();
        if (credential == null) throw ExperimentalPasswordBackupCancelled();
        final result = await unlock(credential.password);
        try {
          _check();
        } catch (_) {
          result.fillRange(0, result.length, 0);
          rethrow;
        }
        return result; // Transfer mutable kit ownership to the restore engine.
      } on ExperimentalBackupPasswordRejected {
        _check();
        error = 'Password incorrect, or this backup cannot be opened.';
      } finally {
        credential?.dispose();
        _credential = null;
      }
    }
  }

  @override
  Future<void> interrupt() {
    _revoked = true;
    _credential?.dispose();
    return _interrupting ??= () async {
      try {
        await Future.wait([
          _prompt.cancel(),
          if (interruptInput != null) interruptInput!(),
        ]);
        try {
          await _running;
        } catch (_) {
          /* Read caller owns the failure. */
        }
      } catch (_) {
        _interrupting = null;
        rethrow;
      }
    }();
  }

  @override
  Future<void> close() {
    _revoked = true;
    if (_closed) return Future.value();
    return _closing ??= () async {
      try {
        await _prompt.cancel();
        try {
          await _running;
        } catch (_) {
          /* Caller owns the read failure. */
        }
        _credential?.dispose();
        _credential = null;
        _running = null;
        _closed = true;
      } catch (_) {
        _closing = null;
        rethrow;
      }
    }();
  }
}
