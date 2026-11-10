/// Bounded encrypted transport finalization. This is a trusted destination-port
/// contract, not native filesystem/provider durability admission or a user UI.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_backup_archive.dart';

/// Own a NEW incomplete destination without replacing any previous good backup.
/// Methods serialize writes; append consumes/copies its argument before return.
/// finishWrites must close/flush, and openRead must independently reopen exactly
/// those sealed bytes. No other actor may change them before/after publication.
/// publish must durably expose exactly this verified object, without overwrite.
/// interrupt joins pending I/O cancellation; abort removes only this incomplete
/// object. release closes owned handles. Failed cleanup remains retryable.
/// A provider unable to satisfy these guarantees cannot implement this port.
abstract interface class ExperimentalArchiveDestination {
  Future<void> append(Uint8List ciphertext);
  Future<void> finishWrites();
  Stream<Uint8List> openRead();
  Future<void> publish();
  Future<void> interrupt();
  Future<void> abort();
  Future<void> release();
}

enum ExperimentalExportPhase {
  ready,
  writing,
  sealing,
  verifying,
  publishing,
  releasing,
  complete,
  cancelled,
  failed,
  reconciliationRequired,
  cleanupRequired,
}

final class ExperimentalExportReceipt {
  ExperimentalExportReceipt._(this.bytes, Uint8List digest)
    : _digest = Uint8List.fromList(digest);
  final int bytes;
  final Uint8List _digest;
  Uint8List get digest => Uint8List.fromList(_digest);
}

final class ExperimentalExportFailure implements Exception {
  ExperimentalExportFailure(
    this.cause, {
    required this.publicationAttempted,
    required this.cleanupRequired,
  });
  final Object cause;
  final bool publicationAttempted, cleanupRequired;
  @override
  String toString() => cleanupRequired
      ? 'Archive cleanup required'
      : publicationAttempted
      ? 'Archive publication needs reconciliation'
      : 'Archive export did not complete';
}

/// Exact-byte readback of a TRUSTED authenticated archive producer. This class
/// does not turn arbitrary input into a valid backup: use the retained writer,
/// which verifies history/kit/payloads and emits its completion record/EOF.
/// Hold source pins until releaseSource; cancelSource interrupts readers only.
/// Source release must join close and support idempotent exact-owner retries.
/// Lifecycle/native revocation MUST call cancel and retain the returned future.
/// One use per destination. Never automatically retry publication or delete an
/// object after publication was attempted, even if its acknowledgement failed.
final class ExperimentalArchiveExport {
  ExperimentalArchiveExport({
    required this.sodium,
    required this.destination,
    required this.openArchive,
    required this.cancelSource,
    required this.releaseSource,
    this.onChanged,
  });
  final SodiumSumo sodium;
  final ExperimentalArchiveDestination destination;
  final Stream<Uint8List> Function() openArchive;
  final Future<void> Function() cancelSource, releaseSource;
  final void Function()? onChanged;
  static const maxBytes =
      ExperimentalBackupArchive.maxAggregateBytes + 1024 * 1024;
  ExperimentalExportPhase _phase = ExperimentalExportPhase.ready;
  ExperimentalExportPhase get phase => _phase;
  Future<ExperimentalExportReceipt>? _running;
  Future<void>? _retrying;
  Future<void>? _cancelling;
  Future<List<Object>>? _interrupting;
  final _revoked = Completer<void>();
  bool _cancelled = false,
      _publicationAttempted = false,
      _aborted = false,
      _releasedDestination = false,
      _releasedSource = false;
  bool get publicationAttempted => _publicationAttempted;

  void _state(ExperimentalExportPhase value) {
    _phase = value;
    try {
      onChanged?.call();
    } catch (_) {
      /* Cannot defeat revocation. */
    }
  }

  void _check() {
    if (_cancelled) throw StateError('Archive export revoked');
  }

  Future<ExperimentalExportReceipt> start() {
    if (_running != null || _cancelled) throw StateError('Export already used');
    final result = Completer<ExperimentalExportReceipt>();
    _running = result.future; // Install before synchronous observer callbacks.
    () async {
      try {
        result.complete(await _perform());
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<List<Object>> _interrupt() {
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<List<Object>>();
    _interrupting = result.future; // Before reentrant native/root revocation.
    () async {
      final errors = <Object>[];
      Future<void> settle(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          errors.add(error);
        }
      }

      await Future.wait([settle(cancelSource), settle(destination.interrupt)]);
      result.complete(errors);
    }();
    return result.future;
  }

  Future<void> cancel() {
    final existing = _cancelling;
    if (existing != null) return existing;
    if ({
      ExperimentalExportPhase.complete,
      ExperimentalExportPhase.cancelled,
      ExperimentalExportPhase.failed,
      ExperimentalExportPhase.reconciliationRequired,
    }.contains(_phase))
      return Future.value();
    final result = Completer<void>();
    _cancelling = result.future;
    () async {
      try {
        await _cancel();
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _cancelling = null;
      }
    }();
    return result.future;
  }

  Future<void> _cancel() async {
    _cancelled = true;
    if (!_revoked.isCompleted) _revoked.complete();
    final interrupted = _interrupt(); // Both interruptions start immediately.
    try {
      await _running;
    } catch (_) {
      /* Start caller owns its result. */
    }
    final errors = List<Object>.of(await interrupted);
    if (_running == null) {
      if (errors.isEmpty) {
        try {
          await _cleanup();
        } catch (error) {
          errors.add(error);
        }
      }
      _state(
        errors.isEmpty
            ? ExperimentalExportPhase.cancelled
            : ExperimentalExportPhase.cleanupRequired,
      );
    }
    if (errors.isNotEmpty ||
        _phase == ExperimentalExportPhase.cleanupRequired) {
      throw ExperimentalExportFailure(
        errors,
        publicationAttempted: _publicationAttempted,
        cleanupRequired: true,
      );
    }
  }

  Future<({int bytes, Uint8List digest})> _copy(
    Stream<Uint8List> input, {
    required bool writing,
  }) async {
    final iterator = StreamIterator<Uint8List>(input),
        hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
    var closedHash = false, total = 0;
    try {
      while (true) {
        _check();
        final next = await Future.any<bool?>([
          iterator.moveNext(),
          _revoked.future.then<bool?>((_) => null),
        ]);
        _check();
        if (next == false) break;
        final part = iterator.current;
        if (part.isEmpty ||
            part.length > ExperimentalBackupArchive.maxInputChunk ||
            total + part.length > maxBytes)
          throw const FormatException('Archive transport bounds');
        final copy = Uint8List.fromList(part);
        total += copy.length;
        hash.add(copy);
        if (writing) await destination.append(copy);
        _check();
      }
      final digest = await hash.close();
      closedHash = true;
      _check();
      if (total == 0) throw const FormatException('Empty archive transport');
      return (bytes: total, digest: digest);
    } catch (_) {
      // An upstream cancellation finalizer may itself need the adapter's
      // interrupt acknowledgement. Start it before joining iterator.cancel.
      await _interrupt();
      rethrow;
    } finally {
      try {
        await iterator.cancel();
      } finally {
        if (!closedHash) await hash.close();
      }
    }
  }

  Future<ExperimentalExportReceipt> _perform() async {
    Object? failure;
    ExperimentalExportReceipt? receipt;
    try {
      _state(ExperimentalExportPhase.writing);
      _check();
      final written = await _copy(openArchive(), writing: true);
      _state(ExperimentalExportPhase.sealing);
      _check();
      await destination.finishWrites();
      _check();
      _state(ExperimentalExportPhase.verifying);
      _check();
      final read = await _copy(destination.openRead(), writing: false);
      if (written.bytes != read.bytes ||
          !sodium.memcmp(written.digest, read.digest))
        throw const FormatException('Archive readback mismatch');
      _state(ExperimentalExportPhase.publishing);
      _check();
      _publicationAttempted = true;
      await destination.publish();
      _check();
      receipt = ExperimentalExportReceipt._(written.bytes, written.digest);
    } catch (error) {
      failure = error;
      // Interrupt before cleanup so stalled adapter I/O cannot be ignored.
      final errors = await _interrupt();
      if (errors.isNotEmpty)
        failure = (operation: failure, interruption: errors);
    }
    _state(ExperimentalExportPhase.releasing);
    Object? cleanup;
    if (_interrupting != null && (await _interrupting!).isNotEmpty) {
      cleanup = StateError('Archive interruption remains unresolved');
    } else {
      try {
        await _cleanup();
      } catch (error) {
        cleanup = error;
      }
    }
    if (_interrupting != null && (await _interrupting!).isNotEmpty) {
      cleanup ??= StateError('Archive interruption remains unresolved');
    }
    if (cleanup != null) {
      _state(ExperimentalExportPhase.cleanupRequired);
      throw ExperimentalExportFailure(
        (operation: failure, cleanup: cleanup),
        publicationAttempted: _publicationAttempted,
        cleanupRequired: true,
      );
    }
    if (failure != null || _cancelled) {
      _state(
        _publicationAttempted
            ? ExperimentalExportPhase.reconciliationRequired
            : _cancelled
            ? ExperimentalExportPhase.cancelled
            : ExperimentalExportPhase.failed,
      );
      throw ExperimentalExportFailure(
        failure ?? StateError('Export revoked'),
        publicationAttempted: _publicationAttempted,
        cleanupRequired: false,
      );
    }
    _state(ExperimentalExportPhase.complete);
    return receipt!;
  }

  Future<void> _cleanup() async {
    Future<void> checkInterruption() async {
      if (_interrupting != null && (await _interrupting!).isNotEmpty)
        throw StateError('Archive interruption remains unresolved');
    }

    await checkInterruption();
    if (!_publicationAttempted && !_aborted) {
      await destination.abort();
      _aborted = true;
    }
    if (!_releasedDestination) {
      await destination.release();
      _releasedDestination = true;
    }
    // Keep source pins while any writer/reader/destination close is unresolved.
    await checkInterruption();
    if (!_releasedSource) {
      await releaseSource();
      _releasedSource = true;
    }
  }

  Future<void> retryCleanup() {
    if (_phase != ExperimentalExportPhase.cleanupRequired)
      throw StateError('No failed cleanup to retry');
    final existing = _retrying;
    if (existing != null) return existing;
    final result = Completer<void>();
    _retrying = result.future;
    () async {
      try {
        // Retry failed interrupts before releasing the exact retained owners.
        if (_interrupting != null && (await _interrupting!).isNotEmpty) {
          _interrupting = null;
          final errors = await _interrupt();
          if (errors.isNotEmpty)
            throw StateError('Archive interruption retry failed');
        }
        await _cleanup();
        _state(
          _publicationAttempted
              ? ExperimentalExportPhase.reconciliationRequired
              : _cancelled
              ? ExperimentalExportPhase.cancelled
              : ExperimentalExportPhase.failed,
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
