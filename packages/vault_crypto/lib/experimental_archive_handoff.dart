/// Verified ciphertext handoff to a user-selected, potentially mutable file.
/// Distinct from private immutable/durable publication. Generated candidate.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_archive_export.dart';

/// Independently open exactly one previously published private encrypted archive.
/// Native binds its private immutable identity/lease and actual live store scope.
/// No deletion/key/plaintext/path capability; close never removes the archive.
abstract interface class ExperimentalPublishedArchiveSource {
  Stream<Uint8List> read();
  Future<void> interrupt();
  Future<void> close();
}

/// New empty user-selected file, chosen before unlocking/loading a kit. Append
/// copies/consumes bounded CIPHERTEXT; finish closes/flushes writer; readback
/// independently reopens the SAME identity and closes at EOF. Interrupt/close
/// join late IO, retain failed owners and never overwrite/delete an older file.
/// This offers no immutable/exclusive/provider-cloud durability guarantee.
abstract interface class ExperimentalEncryptedArchiveTarget {
  Future<void> append(Uint8List ciphertext);
  Future<void> finishWrites();
  Stream<Uint8List> readback();
  Future<void> interrupt();
  Future<void> close();
}

enum ExperimentalArchiveHandoffPhase {
  idle,
  copying,
  flushing,
  verifying,
  closing,
  complete,
  failed,
  cancelled,
  cleanupRequired,
}

final class ExperimentalArchiveHandoffFailure implements Exception {
  ExperimentalArchiveHandoffFailure({
    required this.writeAttempted,
    required this.readbackVerified,
    required this.cleanupRequired,
  });
  final bool writeAttempted, readbackVerified, cleanupRequired;
  @override
  String toString() => cleanupRequired
      ? 'Encrypted backup handoff cleanup required'
      : 'Encrypted backup handoff did not finish; selected file may remain';
}

/// Readback matched the authenticated producer's immutable private receipt at
/// check time. The external file remains user/provider mutable afterwards.
final class ExperimentalArchiveHandoffReceipt {
  ExperimentalArchiveHandoffReceipt._(this.bytes, Uint8List digest)
    : _digest = Uint8List.fromList(digest);
  final int bytes;
  final Uint8List _digest;
  Uint8List get digest => Uint8List.fromList(_digest);
}

/// Own BOTH capabilities before starting. Trusted export receipt comes from the
/// retained authenticated producer/private finalizer, never arbitrary input.
/// No key, document plaintext, publication/deletion or automatic rewrite API.
final class ExperimentalArchiveHandoff {
  ExperimentalArchiveHandoff({
    required this.sodium,
    required this.source,
    required this.target,
    required ExperimentalExportReceipt expected,
    required this.isCurrent,
    this.onChanged,
  }) : _bytes = expected.bytes,
       _digest = expected.digest {
    if (_bytes < 1 ||
        _bytes > ExperimentalArchiveExport.maxBytes ||
        _digest.length != 32) {
      throw ArgumentError('Encrypted archive receipt bounds');
    }
  }
  final SodiumSumo sodium;
  final ExperimentalPublishedArchiveSource source;
  final ExperimentalEncryptedArchiveTarget target;
  final bool Function() isCurrent;
  final void Function()? onChanged;
  final int _bytes;
  final Uint8List _digest;
  final _revoked = Completer<void>();
  Future<ExperimentalArchiveHandoffReceipt>? _running;
  Future<List<Object>>? _interrupting;
  Future<void>? _cancelling;
  bool _cancelled = false,
      _finished = false,
      _writeAttempted = false,
      _verified = false,
      _targetClosed = false,
      _sourceClosed = false;
  ExperimentalArchiveHandoffPhase _phase = ExperimentalArchiveHandoffPhase.idle;
  ExperimentalArchiveHandoffPhase get phase => _phase;
  bool get isBusy =>
      (_running != null && !_finished) ||
      _phase == ExperimentalArchiveHandoffPhase.cleanupRequired;
  void _state(ExperimentalArchiveHandoffPhase value) {
    _phase = value;
    try {
      onChanged?.call();
    } catch (_) {
      /* Observers cannot defeat ownership. */
    }
  }

  void _check() {
    if (_cancelled || !isCurrent())
      throw StateError('Encrypted archive handoff revoked');
  }

  ExperimentalArchiveHandoffFailure _failure(bool cleanup) =>
      ExperimentalArchiveHandoffFailure(
        writeAttempted: _writeAttempted,
        readbackVerified: _verified,
        cleanupRequired: cleanup,
      );
  Future<ExperimentalArchiveHandoffReceipt> start() {
    if (_running != null || _cancelled)
      throw StateError('Handoff already used');
    final result = Completer<ExperimentalArchiveHandoffReceipt>();
    _running = result.future;
    () async {
      try {
        final receipt = await _perform();
        _finished = true;
        result.complete(receipt);
      } catch (error, trace) {
        _finished = true;
        result.completeError(error, trace);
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
      final failures = <Object>[];
      Future<void> settle(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          failures.add(error);
        }
      }

      await Future.wait([settle(source.interrupt), settle(target.interrupt)]);
      if (failures.isNotEmpty) _interrupting = null;
      result.complete(failures);
    }();
    return result.future;
  }

  Future<void> _cleanup({required bool interrupt}) async {
    if (interrupt && (await _interrupt()).isNotEmpty) throw _failure(true);
    // Retain source ownership until destination close succeeds. Closing never
    // removes the good private archive or any partial/previous external file.
    if (!_targetClosed) {
      await target.close();
      _targetClosed = true;
    }
    if (!_sourceClosed) {
      await source.close();
      _sourceClosed = true;
    }
  }

  Future<void> _race(Future<void> operation) async {
    await Future.any<void>([
      operation,
      _revoked.future.then<void>(
        (_) => throw StateError('Encrypted copy cancelled'),
      ),
    ]);
    _check();
  }

  Future<void> _verify(Stream<Uint8List> input, {required bool writing}) async {
    final iterator = StreamIterator(input),
        hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
    var total = 0, hashClosed = false;
    try {
      while (true) {
        _check();
        final next = await Future.any<bool>([
          iterator.moveNext(),
          _revoked.future.then<bool>(
            (_) => throw StateError('Encrypted copy cancelled'),
          ),
        ]);
        _check();
        if (!next) break;
        final bytes = iterator.current;
        if (bytes.isEmpty ||
            bytes.length > 65536 ||
            total + bytes.length > _bytes) {
          throw const FormatException('Encrypted handoff input bounds');
        }
        final copy = Uint8List.fromList(bytes);
        total += copy.length;
        hash.add(copy);
        if (writing) {
          _writeAttempted = true; // Before any uncertain external write.
          await _race(target.append(copy));
        }
        _check();
      }
      final digest = await hash.close();
      hashClosed = true;
      _check();
      if (total != _bytes || !sodium.memcmp(digest, _digest)) {
        throw const FormatException('Encrypted handoff readback mismatch');
      }
    } catch (_) {
      // Signal out of band before joining a stream whose cancellation may wait
      // for the source/target native close acknowledgment.
      await _interrupt();
      rethrow;
    } finally {
      try {
        await iterator.cancel();
      } finally {
        if (!hashClosed) await hash.close();
      }
    }
  }

  Future<ExperimentalArchiveHandoffReceipt> _perform() async {
    var failed = false;
    try {
      _check();
      _state(ExperimentalArchiveHandoffPhase.copying);
      _check();
      await _verify(source.read(), writing: true);
      _check();
      _state(ExperimentalArchiveHandoffPhase.flushing);
      _check();
      await _race(target.finishWrites());
      _state(ExperimentalArchiveHandoffPhase.verifying);
      _check();
      await _verify(target.readback(), writing: false);
      _verified = true;
      _check();
    } catch (_) {
      failed = true;
    }
    try {
      _state(ExperimentalArchiveHandoffPhase.closing);
      await _cleanup(interrupt: failed || _cancelled);
    } catch (_) {
      await _interrupt(); // Retain exact failed owners; retry only explicitly.
      _state(ExperimentalArchiveHandoffPhase.cleanupRequired);
      throw _failure(true);
    }
    if (failed || _cancelled) {
      _state(
        _cancelled
            ? ExperimentalArchiveHandoffPhase.cancelled
            : ExperimentalArchiveHandoffPhase.failed,
      );
      throw _failure(false);
    }
    try {
      _check();
      _state(ExperimentalArchiveHandoffPhase.complete);
      _check();
      return ExperimentalArchiveHandoffReceipt._(_bytes, _digest);
    } catch (_) {
      _state(
        _cancelled
            ? ExperimentalArchiveHandoffPhase.cancelled
            : ExperimentalArchiveHandoffPhase.failed,
      );
      throw _failure(
        false,
      ); // A verified file may already exist; never rewrite.
    }
  }

  Future<void> cancel() {
    if (_finished && _phase != ExperimentalArchiveHandoffPhase.cleanupRequired)
      return Future.value();
    _cancelled = true;
    if (!_revoked.isCompleted) _revoked.complete();
    return _cancelling ??= _cancel();
  }

  Future<void> _cancel() async {
    try {
      final errors = await _interrupt();
      try {
        await _running;
      } catch (_) {
        /* Failed owners are retried below. */
      }
      if (errors.isNotEmpty) throw _failure(true);
      await _cleanup(interrupt: false);
      _state(ExperimentalArchiveHandoffPhase.cancelled);
    } catch (_) {
      _cancelling = null;
      _state(ExperimentalArchiveHandoffPhase.cleanupRequired);
      throw _failure(true);
    }
  }
}
