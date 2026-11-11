/// Explicit plaintext original-file copy. Trusted owned ports, not UI consent.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

/// An already fully authenticated, catalog/current-action-bound one-use source.
/// replay must enforce exact prepared ciphertext fingerprints before releasing
/// each borrowed plaintext chunk, and clear it after append settles. Interrupt
/// revokes protected keys/readers; close joins IO and retains failed releases.
/// This interface does not authenticate arbitrary implementations by itself.
abstract interface class ExperimentalOriginalDocumentSource {
  int get plaintextBytes;
  Future<void> replay(Future<void> Function(Uint8List) append);
  Future<void> interrupt();
  Future<void> close();
}

/// Own a user-selected NEW empty nontruncating original-file destination.
/// begin binds verified length; append borrows/copies until its Future settles.
/// finish flushes/closes. readback independently opens SAME identity and joins
/// its reader on success/error/cancellation. Each consumed plaintext buffer
/// transfers to the consumer for clearing. interrupt/close join late IO and retain uncertain
/// failures. No delete/overwrite/truncate or automatic retry capability.
abstract interface class ExperimentalOriginalDocumentTarget {
  Future<void> begin(int expectedBytes);
  Future<void> append(Uint8List plaintext);
  Future<void> finishWrites();
  Future<void> readback(Future<void> Function(Uint8List) consume);
  Future<void> interrupt();
  Future<void> close();
}

enum ExperimentalOriginalCopyPhase {
  idle,
  opening,
  copying,
  flushing,
  verifying,
  closing,
  complete,
  failed,
  cancelled,
  cleanupRequired,
}

final class ExperimentalOriginalCopyFailure implements Exception {
  ExperimentalOriginalCopyFailure({
    required this.cause,
    required this.writeAttempted,
    required this.readbackVerified,
    required this.cleanupRequired,
  });
  final Object cause;
  final bool writeAttempted, readbackVerified, cleanupRequired;
  @override
  String toString() => cleanupRequired
      ? 'Document copy cleanup requires reconciliation'
      : writeAttempted
      ? 'Document copy did not finish; a decrypted copy may remain'
      : 'Document copy did not start';
}

/// Matching readback at check time, not immutable storage or future protection.
final class ExperimentalOriginalCopyReceipt {
  ExperimentalOriginalCopyReceipt._(this.bytes);
  final int bytes;
}

/// SDK hash finalization is one-shot, even on error. Retain the exact Future;
/// never retry finalization on a possibly freed native state. A failed close
/// remains reconciliation-required; other resources are still released.
final class _DigestOwner {
  _DigestOwner(this.hash);
  final GenericHashConsumer hash;
  Future<Uint8List>? _closing;
  Future<Uint8List> finish() {
    final pending = _closing;
    if (pending != null) return pending;
    final result = Completer<Uint8List>();
    _closing = result.future;
    try {
      hash.close().then(result.complete, onError: result.completeError);
    } catch (error, trace) {
      result.completeError(error, trace);
    }
    return result.future;
  }

  Future<void> clear() async {
    final digest = await finish();
    digest.fillRange(0, digest.length, 0);
  }
}

/// Own BOTH ports before start and retain this owner until cleanup succeeds.
/// Caller must register lifecycle revocation before start, supply current-head
/// checks, explicit original-data consent and fresh presence. This component
/// neither chooses a target nor grants export permission. Bounded plaintext,
/// sequential backpressure, no disk quarantine, no wallet mutation/deletion.
final class ExperimentalOriginalDocumentCopy {
  ExperimentalOriginalDocumentCopy({
    required this.sodium,
    required this.source,
    required this.target,
    required this.isCurrent,
    this.onChanged,
  });
  static const maxBytes = 250 * 1024 * 1024, maxChunkBytes = 65536;
  final SodiumSumo sodium;
  final ExperimentalOriginalDocumentSource source;
  final ExperimentalOriginalDocumentTarget target;
  final bool Function() isCurrent;
  final void Function()? onChanged;
  final _digests = <_DigestOwner>[];
  ExperimentalOriginalCopyPhase _phase = ExperimentalOriginalCopyPhase.idle;
  ExperimentalOriginalCopyPhase get phase => _phase;
  Future<ExperimentalOriginalCopyReceipt>? _running;
  Future<List<Object>>? _interrupting, _cleaning;
  Future<void>? _cancelling, _retrying;
  bool _cancelled = false, _finished = false;
  bool _sourceInterrupted = false, _targetInterrupted = false;
  bool _sourceClosed = false, _targetClosed = false;
  bool _writeAttempted = false, _verified = false;
  bool get writeAttempted => _writeAttempted;
  bool get readbackVerified => _verified;
  bool get isBusy =>
      (_running != null && !_finished) ||
      _cancelling != null ||
      _phase == ExperimentalOriginalCopyPhase.cleanupRequired;
  void _state(ExperimentalOriginalCopyPhase value) {
    _phase = value;
    try {
      onChanged?.call();
    } catch (_) {
      // An observer cannot prevent revocation or resource release.
    }
  }

  void _check() {
    if (_cancelled || !isCurrent() || _cancelled)
      throw StateError('Original document copy revoked');
  }

  ExperimentalOriginalCopyFailure _failure(Object cause, bool cleanup) =>
      ExperimentalOriginalCopyFailure(
        cause: cause,
        writeAttempted: _writeAttempted,
        readbackVerified: _verified,
        cleanupRequired: cleanup,
      );
  Future<ExperimentalOriginalCopyReceipt> start() {
    if (_running != null || _cancelled)
      throw StateError('Original document copy already used');
    final result = Completer<ExperimentalOriginalCopyReceipt>();
    _running = result.future; // Before reentrant observers/port calls.
    () async {
      try {
        result.complete(await _perform());
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _finished = true;
      }
    }();
    return result.future;
  }

  Future<List<Object>> _interrupt() {
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<List<Object>>();
    _interrupting = result.future;
    () async {
      final errors = <Object>[];
      Future<void> attempt(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          errors.add(error);
        }
      }

      await Future.wait([
        if (!_sourceInterrupted)
          attempt(() async {
            await source.interrupt();
            _sourceInterrupted = true;
          }),
        if (!_targetInterrupted)
          attempt(() async {
            await target.interrupt();
            _targetInterrupted = true;
          }),
      ]);
      _interrupting = null;
      result.complete(errors);
    }();
    return result.future;
  }

  Future<List<Object>> _cleanup() {
    final pending = _cleaning;
    if (pending != null) return pending;
    final result = Completer<List<Object>>();
    _cleaning = result.future;
    () async {
      final errors = <Object>[];
      Future<void> attempt(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          errors.add(error);
        }
      }

      // Independent attempts: failed target close must not keep keys live.
      if (!_sourceClosed)
        await attempt(() async {
          await source.close();
          _sourceClosed = true;
        });
      if (!_targetClosed)
        await attempt(() async {
          await target.close();
          _targetClosed = true;
        });
      for (final owner in _digests.toList()) {
        await attempt(() async {
          await owner.clear();
          _digests.remove(owner);
        });
      }
      _cleaning = null;
      result.complete(errors);
    }();
    return result.future;
  }

  _DigestOwner _hash() {
    final owner = _DigestOwner(
      sodium.crypto.genericHash.createConsumer(outLen: 32),
    );
    _digests.add(owner);
    return owner;
  }

  Future<ExperimentalOriginalCopyReceipt> _perform() async {
    Object? failure;
    var length = 0;
    try {
      _check();
      length = source.plaintextBytes;
      if (length < 1 || length > maxBytes)
        throw const FormatException('Original document length bounds');
      final written = _hash();
      _state(ExperimentalOriginalCopyPhase.opening);
      _check();
      _writeAttempted =
          true; // begin can create/open a file before a lost reply.
      await target.begin(length);
      _check();
      var copied = 0;
      _state(ExperimentalOriginalCopyPhase.copying);
      _check();
      var accepting = true, appending = false;
      try {
        await source.replay((borrowed) async {
          _check();
          if (!accepting || appending)
            throw StateError('Original replay callback unavailable');
          if (borrowed.isEmpty ||
              borrowed.length > maxChunkBytes ||
              copied + borrowed.length > length)
            throw const FormatException('Original document replay bounds');
          final copy = Uint8List.fromList(borrowed);
          appending = true;
          try {
            written.hash.add(copy);
            copied += copy.length;
            await target.append(copy);
            _check();
          } finally {
            copy.fillRange(0, copy.length, 0);
            appending = false;
          }
        });
      } finally {
        accepting = false;
      }
      _check();
      if (appending || copied != length)
        throw const FormatException('Original document replay incomplete');
      final expected = await written.finish();
      _check();
      _state(ExperimentalOriginalCopyPhase.flushing);
      _check();
      await target.finishWrites();
      _check();
      _state(ExperimentalOriginalCopyPhase.verifying);
      _check();
      final read = _hash();
      var readBytes = 0;
      var acceptingReadback = true;
      try {
        await target.readback((owned) async {
          try {
            _check();
            if (!acceptingReadback)
              throw StateError('Original readback callback unavailable');
            if (owned.isEmpty ||
                owned.length > maxChunkBytes ||
                readBytes + owned.length > length)
              throw const FormatException('Original document readback bounds');
            read.hash.add(owned);
            readBytes += owned.length;
          } finally {
            owned.fillRange(0, owned.length, 0);
          }
        });
      } finally {
        acceptingReadback = false;
      }
      final actual = await read.finish();
      _check();
      if (readBytes != length || !sodium.memcmp(expected, actual))
        throw const FormatException('Original document readback mismatch');
      _verified = true;
    } catch (error) {
      failure = error;
    }
    _state(ExperimentalOriginalCopyPhase.closing);
    final errors = <Object>[];
    if (failure != null || _cancelled) errors.addAll(await _interrupt());
    errors.addAll(await _cleanup());
    if (errors.isNotEmpty) {
      _state(ExperimentalOriginalCopyPhase.cleanupRequired);
      throw _failure((operation: failure, cleanup: errors), true);
    }
    if (failure != null || _cancelled) {
      _state(
        _cancelled
            ? ExperimentalOriginalCopyPhase.cancelled
            : ExperimentalOriginalCopyPhase.failed,
      );
      throw _failure(failure ?? StateError('Copy cancelled'), false);
    }
    try {
      _check();
      _state(ExperimentalOriginalCopyPhase.complete);
      _check();
    } catch (error) {
      _state(
        _cancelled
            ? ExperimentalOriginalCopyPhase.cancelled
            : ExperimentalOriginalCopyPhase.failed,
      );
      throw _failure(error, false);
    }
    return ExperimentalOriginalCopyReceipt._(length);
  }

  Future<void> cancel() {
    final pending = _cancelling;
    if (pending != null) return pending;
    if (_finished && _phase != ExperimentalOriginalCopyPhase.cleanupRequired)
      return Future.value();
    _cancelled = true; // Before any asynchronous interruption/observer.
    final result = Completer<void>();
    _cancelling = result.future;
    () async {
      try {
        final errors = await _interrupt();
        // A failed interrupt may leave IO blocked. Keep ownership and allow
        // exact retry now, instead of waiting forever for that blocked IO.
        if (errors.isNotEmpty) {
          _state(ExperimentalOriginalCopyPhase.cleanupRequired);
          throw _failure(errors, true);
        }
        try {
          await _running;
        } catch (_) {
          /* Own start result remains failed. */
        }
        if (_running == null) _finished = true;
        errors.addAll(await _cleanup());
        if (errors.isNotEmpty) {
          _state(ExperimentalOriginalCopyPhase.cleanupRequired);
          throw _failure(errors, true);
        }
        _state(ExperimentalOriginalCopyPhase.cancelled);
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _cancelling = null;
      }
    }();
    return result.future;
  }

  Future<void> retryCleanup() {
    final pending = _retrying;
    if (pending != null) return pending;
    if (_phase != ExperimentalOriginalCopyPhase.cleanupRequired)
      throw StateError('No completed copy cleanup to retry');
    if (!_finished && _running != null) return cancel();
    final result = Completer<void>();
    _retrying = result.future;
    () async {
      try {
        final errors = await _interrupt();
        errors.addAll(await _cleanup());
        if (errors.isNotEmpty) throw _failure(errors, true);
        _state(
          _cancelled
              ? ExperimentalOriginalCopyPhase.cancelled
              : ExperimentalOriginalCopyPhase.failed,
        );
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _retrying = null;
      }
    }();
    return result.future;
  }
}
