/// Owned local-ciphertext archive input for the existing restore coordinator.
/// No source/native/UI admission or overwrite/migration authority.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_local_repair.dart';
import 'experimental_restore_archive_input.dart';
import 'experimental_synthetic_store_probe.dart';

final class ExperimentalLocalRepairArchiveInput
    implements ExperimentalRestoreArchiveSource {
  ExperimentalLocalRepairArchiveInput({
    required this.source,
    required this.selection,
    required this.cancelSource,
    required this.closeSource,
    required this.isCurrent,
  });
  final ExperimentalCiphertextSource source;
  final ExperimentalLocalRepairSelection selection;
  final Future<void> Function() cancelSource, closeSource;
  final bool Function() isCurrent;
  SodiumSumo? _sodium;
  SecureKey? _secret;
  Uint8List? _vault, _envelope;
  void Function()? _child;
  Object? _childFailure, _wipeFailure;
  Future<void>? _interrupting, _closing, _releasing;
  bool _prepared = false,
      _started = false,
      _revoked = false,
      _closed = false,
      _notifying = false;
  bool get isClosed => _closed;
  void _check() {
    if (_revoked || _closed || !isCurrent())
      throw StateError('Local repair input revoked');
  }

  /// Called synchronously by UserRestore after kit decoding and joined key-file
  /// close, before archive inspection. No IO and no root/key extraction.
  void prepare({
    required SodiumSumo sodium,
    required SecureKey recoveryKey,
    required Uint8List vaultId,
    required Uint8List envelopeId,
  }) {
    _check();
    if (_prepared ||
        _started ||
        recoveryKey.length != 32 ||
        vaultId.length != 16 ||
        vaultId.every((b) => b == 0) ||
        envelopeId.length != 16 ||
        envelopeId.every((b) => b == 0)) {
      throw StateError('Invalid local repair preparation');
    }
    _vault = Uint8List.fromList(vaultId);
    _envelope = Uint8List.fromList(envelopeId);
    _sodium = sodium;
    _secret = recoveryKey.runUnlockedSync(sodium.secureCopy);
    _prepared = true;
  }

  void _wipe() {
    try {
      _secret?.dispose();
      _secret = null;
      _wipeFailure = null;
    } catch (error) {
      _wipeFailure = error;
    }
  }

  void _revoke() {
    _revoked = true;
    if (_notifying) return;
    _notifying = true;
    try {
      try {
        _child?.call();
        _child = null;
        _childFailure = null;
      } catch (error) {
        _childFailure = error;
      }
      _wipe();
    } finally {
      _notifying = false;
    }
  }

  void _cleanKeys() {
    if (_childFailure != null || _wipeFailure != null)
      throw StateError('Repair key cleanup remains owned');
  }

  Future<void> _release() {
    if (_releasing != null) return _releasing!;
    final result = Completer<void>();
    _releasing = result.future;
    () async {
      try {
        await closeSource();
        _cleanKeys();
        result.complete();
      } catch (error, trace) {
        _releasing = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  @override
  Stream<Uint8List> read() {
    _check();
    if (!_prepared || _started)
      throw StateError('Prepare repair input exactly once');
    _started = true;
    return _read();
  }

  Stream<Uint8List> _read() async* {
    try {
      _check();
      await for (final part in writeExperimentalLocalRepairArchive(
        sodium: _sodium!,
        selection: selection,
        source: source,
        recoveryKey: _secret!,
        kitVaultId: _vault!,
        envelopeId: _envelope!,
        checkActive: _check,
        registerKeyRevocation: (callback) {
          if (callback != null || _childFailure == null) _child = callback;
          if (_revoked && callback != null) _revoke();
        },
        onRecoveryKeyConsumed: () {
          _wipe();
          _cleanKeys();
          _check();
        },
      )) {
        _check();
        yield part;
        _check();
      }
      _check();
    } finally {
      _revoke();
      // Normal EOF also joins/releases the LOCAL source before reaching the
      // restore engine's completion/publication/final root-port cancellation.
      // A failed release is a stream error, never successful EOF/publication.
      await _release();
    }
  }

  @override
  Future<void> interrupt() {
    if (_interrupting != null) return _interrupting!;
    final result = Completer<void>();
    _interrupting = result.future;
    _revoke();
    () async {
      try {
        await cancelSource();
        _cleanKeys();
        result.complete();
      } catch (error, trace) {
        _interrupting = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  @override
  Future<void> close() {
    if (_closing != null) return _closing!;
    final result = Completer<void>();
    _closing = result.future;
    _revoke();
    () async {
      try {
        await interrupt();
        await _release();
        _cleanKeys();
        _closed = true;
        result.complete();
      } catch (error, trace) {
        _closing = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }
}
