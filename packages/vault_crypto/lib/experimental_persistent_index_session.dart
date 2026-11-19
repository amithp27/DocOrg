/// Purpose-separated key/cleanup ownership for a disposable metadata index.
/// This owner never authorizes vault reads/publication or retains a borrowed R0.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_persistent_index.dart';

final class ExperimentalIndexOpeningCleanupRequired implements Exception {
  ExperimentalIndexOpeningCleanupRequired(
    this.owner,
    this.cause,
    this.cleanupError,
  );
  final ExperimentalPersistentIndexSession owner;
  final Object cause, cleanupError;
  @override
  String toString() => 'Index opening requires retained cleanup';
}

final class ExperimentalPersistentIndexSession {
  ExperimentalPersistentIndexSession._(this._port, this._checkCurrent);
  static const kdfContext = 'DSIDX001';
  final ExperimentalPersistentIndexPort _port;
  final void Function() _checkCurrent;
  SecureKey? _derived;
  Uint8List? _transfer;
  bool _revoked = false, _ready = false, _portClosed = false;
  Future<void>? _closing;
  bool get isReleased => _derived == null && _transfer == null && _portClosed;
  void requireReady() {
    if (_revoked || !_ready) throw StateError('Index session unavailable');
    _checkCurrent();
    if (_revoked || !_ready) throw StateError('Index session revoked');
  }

  static Future<ExperimentalPersistentIndexSession> open({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required ExperimentalPersistentIndexPort port,
    required void Function(ExperimentalPersistentIndexSession owner)
    registerOwner,
    required void Function() checkCurrent,
  }) async {
    if (rootKey.length != 32) throw ArgumentError('Index root bounds');
    final owner = ExperimentalPersistentIndexSession._(port, checkCurrent);
    void check() {
      if (owner._revoked) throw StateError('Index opening revoked');
      checkCurrent();
      if (owner._revoked) throw StateError('Index opening revoked');
    }

    try {
      registerOwner(
        owner,
      ); // Before derivation, transfer or any asynchronous IO.
      check();
      owner._derived = sodium.crypto.kdf.deriveFromKey(
        masterKey: rootKey,
        context: kdfContext,
        subkeyId: BigInt.zero,
        subkeyLen: 32,
      );
      check();
      owner._transfer = owner._derived!.runUnlockedSync(Uint8List.fromList);
      await port.open(owner._transfer!);
      check();
      owner._releaseKey();
      check();
      owner._ready = true;
      return owner;
    } catch (error, trace) {
      try {
        await owner.close();
      } catch (cleanup) {
        throw ExperimentalIndexOpeningCleanupRequired(owner, error, cleanup);
      }
      Error.throwWithStackTrace(error, trace);
    } finally {
      // Never mutate a borrowed SecureKey view; only our own mutable IPC copy.
      owner._transfer?.fillRange(0, owner._transfer!.length, 0);
      owner._transfer = null;
    }
  }

  void _releaseKey() {
    _transfer?.fillRange(0, _transfer!.length, 0);
    _transfer = null;
    final key = _derived;
    if (key != null) {
      key.dispose();
      _derived = null;
    }
  }

  void revoke() {
    _revoked = true;
    _ready = false;
    Object? failure;
    StackTrace? trace;
    try {
      _releaseKey();
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }
    try {
      _port.revoke();
    } catch (error, stack) {
      failure ??= error;
      trace ??= stack;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  Future<void> close() {
    if (isReleased) return Future.value();
    final pending = _closing;
    if (pending != null) return pending;
    final done = Completer<void>();
    _closing = done.future;
    Object? failure;
    StackTrace? trace;
    try {
      revoke();
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }
    () async {
      try {
        if (!_portClosed) {
          try {
            await _port.close();
            _portClosed = true;
          } catch (error, stack) {
            failure ??= error;
            trace ??= stack;
          }
        }
        if (failure != null) Error.throwWithStackTrace(failure!, trace!);
        done.complete();
      } catch (error, stack) {
        _closing = null;
        done.completeError(error, stack);
      }
    }();
    return done.future;
  }
}
